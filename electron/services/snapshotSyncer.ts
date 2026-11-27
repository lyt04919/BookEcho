import Database from 'better-sqlite3';
import fs from 'fs';
import path from 'path';
import os from 'os';
import { BookItem, AnnotationItem, HighlightColor } from '../types/ipc';

/** Apple CoreData 时间戳基准偏移量（2001-01-01T00:00:00Z 对应的 Unix 秒数） */
export const COREDATA_OFFSET_SECONDS = 978307200;

/**
 * 将 Apple CoreData 秒级时间戳转换为标准 Unix 毫秒时间戳。
 * @param coreDataSeconds CoreData 时间戳（秒）
 * @returns Unix 毫秒时间戳；若输入为空则返回 `null`
 */
export function coreDataToUnixMs(coreDataSeconds: number | null | undefined): number | null {
  if (coreDataSeconds === null || coreDataSeconds === undefined) return null;
  return Math.round((coreDataSeconds + COREDATA_OFFSET_SECONDS) * 1000);
}

/**
 * 将 Apple Books 数据库中的高亮样式编号与下划线标志映射为语义色键名。
 * @param style `ZANNOTATIONSTYLE` 样式值
 * @param isUnderline `ZANNOTATIONISUNDERLINE` 下划线标志（`1` 表示下划线）
 * @returns 对应的 `HighlightColor` 键名
 */
export function mapStyleToColorKey(style: number, isUnderline: number): HighlightColor {
  if (isUnderline === 1) return 'underline';
  switch (style) {
    case 1: return 'green';
    case 2: return 'blue';
    case 3: return 'yellow';
    case 4: return 'pink';
    case 5: return 'purple';
    default: return 'yellow';
  }
}

export interface SyncerOptions {
  customBkDir?: string;
  customAeDir?: string;
  cacheDir: string;
}

function hasSqliteWithPrefix(dir: string, prefix: string): boolean {
  try {
    return fs.readdirSync(dir).some(f => f.startsWith(prefix) && f.endsWith('.sqlite'));
  } catch (err: any) {
    if (err && (err.code === 'ENOENT' || err.code === 'ENOTDIR')) {
      return false;
    }
    throw err;
  }
}

/**
 * 智能识别用户选择的 Apple Books 数据目录结构：
 * 支持 Documents / com.apple.iBooksX / Data / BKLibrary / AEAnnotation / 平铺备份目录
 */
export function resolveAppleBooksDirs(selectedDir: string): { bkDir: string; aeDir: string } {
  const candidates = [
    selectedDir,
    path.join(selectedDir, 'Documents'),
    path.join(selectedDir, 'Data', 'Documents')
  ];

  for (const base of candidates) {
    const subBk = path.join(base, 'BKLibrary');
    const subAe = path.join(base, 'AEAnnotation');
    if (hasSqliteWithPrefix(subBk, 'BKLibrary') || hasSqliteWithPrefix(subAe, 'AEAnnotation')) {
      return { bkDir: subBk, aeDir: subAe };
    }
  }

  const baseName = path.basename(selectedDir);
  if (baseName === 'BKLibrary' || hasSqliteWithPrefix(selectedDir, 'BKLibrary')) {
    if (hasSqliteWithPrefix(selectedDir, 'AEAnnotation')) {
      return { bkDir: selectedDir, aeDir: selectedDir };
    }
    return {
      bkDir: selectedDir,
      aeDir: path.join(path.dirname(selectedDir), 'AEAnnotation')
    };
  }

  if (baseName === 'AEAnnotation' || hasSqliteWithPrefix(selectedDir, 'AEAnnotation')) {
    return {
      bkDir: path.join(path.dirname(selectedDir), 'BKLibrary'),
      aeDir: selectedDir
    };
  }

  return {
    bkDir: path.join(selectedDir, 'BKLibrary'),
    aeDir: path.join(selectedDir, 'AEAnnotation')
  };
}

/**
 * Apple Books 原生 SQLite 数据库只读快照同步器。
 * 通过复制源库及 WAL/SHM 文件到本地缓存目录，避免直接锁定 Apple Books 正在使用的数据库。
 */
export class SnapshotSyncer {
  private cacheDir: string;
  private bkDir: string;
  private aeDir: string;
  private snapshotSignatures: Map<string, string> = new Map();

  constructor(options: SyncerOptions) {
    this.cacheDir = options.cacheDir;
    fs.mkdirSync(this.cacheDir, { recursive: true });

    const homeDir = os.homedir();
    const defaultBooksContainer = path.join(
      homeDir,
      'Library/Containers/com.apple.iBooksX/Data/Documents'
    );

    this.bkDir = options.customBkDir || path.join(defaultBooksContainer, 'BKLibrary');
    this.aeDir = options.customAeDir || path.join(defaultBooksContainer, 'AEAnnotation');
  }

  private findDatabaseFile(dir: string, prefix: string): string | null {
    try {
      const files = fs.readdirSync(dir);
      const dbFile = files.find(f => f.startsWith(prefix) && f.endsWith('.sqlite'));
      return dbFile ? path.join(dir, dbFile) : null;
    } catch (err: any) {
      if (err && (err.code === 'ENOENT' || err.code === 'ENOTDIR')) {
        return null;
      }
      // 保留 EPERM / EACCES 等权限错误，确保上层能够触发 macOS 授权引导
      throw err;
    }
  }

  private getSourceSignature(sourceDbPath: string): string {
    try {
      const stat = fs.statSync(sourceDbPath);
      let sig = `${stat.mtimeMs}:${stat.size}`;
      const wal = `${sourceDbPath}-wal`;
      if (fs.existsSync(wal)) {
        const wStat = fs.statSync(wal);
        sig += `|wal:${wStat.mtimeMs}:${wStat.size}`;
      } else {
        sig += '|wal:none';
      }
      const shm = `${sourceDbPath}-shm`;
      if (fs.existsSync(shm)) {
        const sStat = fs.statSync(shm);
        sig += `|shm:${sStat.mtimeMs}:${sStat.size}`;
      } else {
        sig += '|shm:none';
      }
      return sig;
    } catch {
      return '';
    }
  }

  private createSnapshot(sourceDbPath: string, targetName: string): string {
    const targetDbPath = path.join(this.cacheDir, targetName);
    const sourceSig = this.getSourceSignature(sourceDbPath);
    const cachedSig = this.snapshotSignatures.get(targetName);

    // 若源库与其 WAL/SHM 无任何变化且目标快照存在，直接复用快照，避免重复巨量 IO
    if (sourceSig && cachedSig === sourceSig && fs.existsSync(targetDbPath)) {
      return targetDbPath;
    }

    fs.copyFileSync(sourceDbPath, targetDbPath);

    // 同步复制 WAL 和 SHM（如果存在），保证只读查询数据完整且不锁死主库
    // 若源文件不存在但目标缓存存在（说明已被 checkpoint 清理），必须清理旧文件以避免 SQLITE_CORRUPT
    const walSource = `${sourceDbPath}-wal`;
    const walTarget = `${targetDbPath}-wal`;
    if (fs.existsSync(walSource)) {
      fs.copyFileSync(walSource, walTarget);
    } else if (fs.existsSync(walTarget)) {
      fs.unlinkSync(walTarget);
    }

    const shmSource = `${sourceDbPath}-shm`;
    const shmTarget = `${targetDbPath}-shm`;
    if (fs.existsSync(shmSource)) {
      fs.copyFileSync(shmSource, shmTarget);
    } else if (fs.existsSync(shmTarget)) {
      fs.unlinkSync(shmTarget);
    }

    if (sourceSig) {
      this.snapshotSignatures.set(targetName, sourceSig);
    }

    return targetDbPath;
  }

  /**
   * 从 Apple Books `BKLibrary` 与 `AEAnnotation` 快照中提取所有有效图书及其高亮数量。
   * @returns 按最近打开时间倒序排列的图书列表
   * @throws 当 macOS 拒绝访问受保护目录（如 `EPERM`/`EACCES`）时向上抛出系统错误
   */
  public extractBooks(): BookItem[] {
    const sourceBk = this.findDatabaseFile(this.bkDir, 'BKLibrary');
    if (!sourceBk) return [];

    const sourceAe = this.findDatabaseFile(this.aeDir, 'AEAnnotation');
    let highlightCounts: Record<string, number> = {};
    if (sourceAe) {
      const snapshotAe = this.createSnapshot(sourceAe, 'snapshot_AEAnnotation_count.sqlite');
      const aeDb = new Database(snapshotAe, { readonly: true });
      try {
        const counts = aeDb.prepare(`
          SELECT ZANNOTATIONASSETID as assetId, count(*) as cnt
          FROM ZAEANNOTATION
          WHERE ZANNOTATIONDELETED = 0
            AND ((ZANNOTATIONSELECTEDTEXT IS NOT NULL AND TRIM(ZANNOTATIONSELECTEDTEXT) != '')
                 OR (ZANNOTATIONNOTE IS NOT NULL AND TRIM(ZANNOTATIONNOTE) != ''))
          GROUP BY ZANNOTATIONASSETID
        `).all() as { assetId: string; cnt: number }[];
        counts.forEach(row => {
          highlightCounts[row.assetId] = row.cnt;
        });
      } finally {
        aeDb.close();
      }
    }

    const snapshotBk = this.createSnapshot(sourceBk, 'snapshot_BKLibrary.sqlite');
    const db = new Database(snapshotBk, { readonly: true });
    let rows: any[] = [];
    try {
      rows = db.prepare(`
        SELECT
          ZASSETID AS assetId,
          ZTITLE AS title,
          ZAUTHOR AS author,
          ZGENRE AS genre,
          ZPATH AS epubPath,
          ZREADINGPROGRESS AS readingProgress,
          ZLASTOPENDATE AS lastOpenDate,
          ZCOVERURL AS coverUrl
        FROM ZBKLIBRARYASSET
        WHERE ZTITLE IS NOT NULL AND ZASSETID IS NOT NULL
        ORDER BY ZLASTOPENDATE DESC
      `).all() as any[];
    } finally {
      db.close();
    }

    return rows.map(r => ({
      assetId: r.assetId,
      title: r.title,
      author: r.author || null,
      genre: r.genre || null,
      epubPath: r.epubPath || null,
      readingProgress: typeof r.readingProgress === 'number' ? r.readingProgress : 0,
      lastOpenDateMs: coreDataToUnixMs(r.lastOpenDate),
      coverUrl: r.coverUrl || null,
      highlightsCount: highlightCounts[r.assetId] || 0
    }));
  }

  /**
   * 同步并获取书架图书列表（`extractBooks` 的语义别名）。
   * @returns 图书列表
   */
  public syncAndGetBooks(): BookItem[] {
    return this.extractBooks();
  }

  /**
   * 从 Apple Books `AEAnnotation` 快照中提取未删除的有效高亮与批注记录。
   * @param assetId 可选，仅筛选指定书籍的 `ZANNOTATIONASSETID`
   * @returns 原始高亮与批注列表
   * @throws 当 macOS 拒绝访问受保护目录时向上抛出系统错误
   */
  public extractAnnotations(assetId?: string): AnnotationItem[] {
    const sourceAe = this.findDatabaseFile(this.aeDir, 'AEAnnotation');
    if (!sourceAe) return [];

    const snapshotAe = this.createSnapshot(sourceAe, 'snapshot_AEAnnotation.sqlite');
    const db = new Database(snapshotAe, { readonly: true });
    let rows: any[] = [];

    try {
      let sql = `
        SELECT
          ZANNOTATIONUUID AS uuid,
          ZANNOTATIONASSETID AS assetId,
          ZANNOTATIONSELECTEDTEXT AS selectedText,
          ZANNOTATIONNOTE AS note,
          ZANNOTATIONREPRESENTATIVETEXT AS representativeText,
          ZANNOTATIONSTYLE AS style,
          ZANNOTATIONISUNDERLINE AS isUnderline,
          ZANNOTATIONLOCATION AS locationCfi,
          ZANNOTATIONCREATIONDATE AS creationDate,
          ZANNOTATIONMODIFICATIONDATE AS modificationDate,
          ZFUTUREPROOFING5 AS chapterTitleHint
        FROM ZAEANNOTATION
        WHERE ZANNOTATIONDELETED = 0
          AND ((ZANNOTATIONSELECTEDTEXT IS NOT NULL AND TRIM(ZANNOTATIONSELECTEDTEXT) != '')
               OR (ZANNOTATIONNOTE IS NOT NULL AND TRIM(ZANNOTATIONNOTE) != ''))
      `;

      const params: any[] = [];
      if (assetId) {
        sql += ` AND ZANNOTATIONASSETID = ?`;
        params.push(assetId);
      }
      sql += ` ORDER BY ZANNOTATIONLOCATION ASC, ZANNOTATIONCREATIONDATE ASC`;

      rows = db.prepare(sql).all(...params) as any[];
    } finally {
      db.close();
    }

    return rows.map(r => ({
      uuid: r.uuid,
      assetId: r.assetId,
      selectedText: r.selectedText || '',
      note: r.note || null,
      representativeText: r.representativeText || null,
      colorKey: mapStyleToColorKey(r.style || 0, r.isUnderline || 0),
      locationCfi: r.locationCfi || null,
      chapterTitle: r.chapterTitleHint || '默认章节',
      creationDateMs: coreDataToUnixMs(r.creationDate) || Date.now(),
      modificationDateMs: coreDataToUnixMs(r.modificationDate) || Date.now(),
      sortIndex: 0
    }));
  }

  /**
   * 获取原始高亮与批注列表（`extractAnnotations` 的语义别名）。
   * @param assetId 可选图书 ID
   * @returns 原始高亮与批注列表
   */
  public getRawAnnotations(assetId?: string): AnnotationItem[] {
    return this.extractAnnotations(assetId);
  }
}
