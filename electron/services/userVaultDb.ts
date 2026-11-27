import Database from 'better-sqlite3';
import { ColorSemanticConfig, HighlightColor } from '../types/ipc';

/** 用户扩展库中单条批注的附加元数据记录 */
export interface AnnotationMetaRecord {
  annotationUuid: string;
  customNote: string;
  isStarred: boolean;
  resolvedChapter: string | null;
  sortIndex: number;
}

/**
 * 本地用户扩展数据库封装类（基于 `better-sqlite3`）。
 * 负责持久化存储批注延伸笔记、星标状态、标签体系、色彩语义及应用设置。
 */
export class UserVaultDb {
  private db: Database.Database;

  constructor(dbPath: string) {
    this.db = new Database(dbPath);
    this.initTables();
    this.seedDefaultColorSemantics();
  }

  private initTables(): void {
    this.db.exec(`
      CREATE TABLE IF NOT EXISTS annotation_meta (
        annotation_uuid TEXT PRIMARY KEY,
        custom_note TEXT DEFAULT '',
        is_starred INTEGER DEFAULT 0,
        resolved_chapter TEXT DEFAULT NULL,
        sort_index REAL DEFAULT 0,
        updated_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS annotation_tags (
        annotation_uuid TEXT NOT NULL,
        tag_name TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (annotation_uuid, tag_name)
      );

      CREATE TABLE IF NOT EXISTS tag_definitions (
        tag_name TEXT PRIMARY KEY,
        created_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS color_semantics (
        color_key TEXT PRIMARY KEY,
        label TEXT NOT NULL,
        hex_color TEXT NOT NULL
      );

      CREATE TABLE IF NOT EXISTS app_settings (
        setting_key TEXT PRIMARY KEY,
        setting_value TEXT NOT NULL
      );
    `);
  }

  private seedDefaultColorSemantics(): void {
    const defaults: ColorSemanticConfig[] = [
      { colorKey: 'yellow', label: '核心论点', hexColor: '#F5A623' },
      { colorKey: 'green', label: '行动与实践', hexColor: '#5CB85C' },
      { colorKey: 'blue', label: '概念与背景', hexColor: '#4A90E2' },
      { colorKey: 'pink', label: '灵感与金句', hexColor: '#E86F88' },
      { colorKey: 'purple', label: '存疑与深思', hexColor: '#9B6B9E' },
      { colorKey: 'underline', label: '重点下划线', hexColor: '#D9534F' }
    ];

    const insert = this.db.prepare(`
      INSERT OR IGNORE INTO color_semantics (color_key, label, hex_color)
      VALUES (?, ?, ?)
    `);

    for (const item of defaults) {
      insert.run(item.colorKey, item.label, item.hexColor);
    }
  }

  /**
   * 获取全部高亮颜色的语义名称与十六进制色值配置。
   * @returns 色彩语义配置数组
   */
  public getColorSemantics(): ColorSemanticConfig[] {
    const rows = this.db.prepare(`
      SELECT color_key as colorKey, label, hex_color as hexColor
      FROM color_semantics
    `).all() as ColorSemanticConfig[];
    return rows;
  }

  /**
   * 更新指定高亮颜色的语义标签与可选十六进制色值。
   * @param colorKey 高亮颜色键名
   * @param label 新的语义标签名称（空白字符串将被忽略）
   * @param hexColor 可选的 `#RRGGBB` 格式色值
   */
  public updateColorSemantic(colorKey: HighlightColor, label: string, hexColor?: string): void {
    const cleanLabel = label.trim();
    if (!cleanLabel) return;
    if (hexColor && /^#[0-9A-Fa-f]{6}$/.test(hexColor.trim())) {
      this.db.prepare(`
        UPDATE color_semantics SET label = ?, hex_color = ? WHERE color_key = ?
      `).run(cleanLabel, hexColor.trim(), colorKey);
    } else {
      this.db.prepare(`
        UPDATE color_semantics SET label = ? WHERE color_key = ?
      `).run(cleanLabel, colorKey);
    }
  }

  /**
   * 查询单条批注的用户扩展元数据。
   * @param uuid Apple Books 批注 UUID
   * @returns 元数据记录；若不存在则返回 `null`
   */
  public getAnnotationMeta(uuid: string): AnnotationMetaRecord | null {
    const row = this.db.prepare(`
      SELECT
        annotation_uuid as annotationUuid,
        custom_note as customNote,
        is_starred as isStarred,
        resolved_chapter as resolvedChapter,
        sort_index as sortIndex
      FROM annotation_meta
      WHERE annotation_uuid = ?
    `).get(uuid) as {
      annotationUuid: string;
      customNote: string | null;
      isStarred: number;
      resolvedChapter: string | null;
      sortIndex: number | null;
    } | undefined;

    if (!row) return null;
    return {
      annotationUuid: row.annotationUuid,
      customNote: row.customNote || '',
      isStarred: row.isStarred === 1,
      resolvedChapter: row.resolvedChapter || null,
      sortIndex: row.sortIndex || 0
    };
  }

  /**
   * 批量加载全库批注元数据并按 UUID 索引，用于避免列表/检索场景下的 N+1 查询。
   * @returns 以 `annotationUuid` 为键的元数据映射表
   */
  public getAllAnnotationMetas(): Map<string, AnnotationMetaRecord> {
    const rows = this.db.prepare(`
      SELECT
        annotation_uuid as annotationUuid,
        custom_note as customNote,
        is_starred as isStarred,
        resolved_chapter as resolvedChapter,
        sort_index as sortIndex
      FROM annotation_meta
    `).all() as any[];

    const map = new Map<string, AnnotationMetaRecord>();
    for (const row of rows) {
      map.set(row.annotationUuid, {
        annotationUuid: row.annotationUuid,
        customNote: row.customNote || '',
        isStarred: row.isStarred === 1,
        resolvedChapter: row.resolvedChapter || null,
        sortIndex: row.sortIndex || 0
      });
    }
    return map;
  }

  /**
   * 插入或局部更新指定批注的用户扩展元数据（延伸笔记、星标、已解析章节等）。
   * @param uuid 批注 UUID
   * @param updates 需要更新的字段集合
   */
  public updateAnnotationMeta(
    uuid: string,
    updates: {
      customNote?: string;
      isStarred?: boolean;
      resolvedChapter?: string;
      sortIndex?: number;
    }
  ): void {
    const now = Date.now();
    const existing = this.getAnnotationMeta(uuid);

    if (existing) {
      const newNote = updates.customNote !== undefined ? updates.customNote : existing.customNote;
      const newStarred = updates.isStarred !== undefined ? (updates.isStarred ? 1 : 0) : (existing.isStarred ? 1 : 0);
      const newChapter = updates.resolvedChapter !== undefined ? updates.resolvedChapter : existing.resolvedChapter;
      const newSort = updates.sortIndex !== undefined ? updates.sortIndex : existing.sortIndex;

      this.db.prepare(`
        UPDATE annotation_meta
        SET custom_note = ?, is_starred = ?, resolved_chapter = ?, sort_index = ?, updated_at = ?
        WHERE annotation_uuid = ?
      `).run(newNote, newStarred, newChapter, newSort, now, uuid);
    } else {
      this.db.prepare(`
        INSERT INTO annotation_meta (
          annotation_uuid, custom_note, is_starred, resolved_chapter, sort_index, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?)
      `).run(
        uuid,
        updates.customNote || '',
        updates.isStarred ? 1 : 0,
        updates.resolvedChapter || null,
        updates.sortIndex || 0,
        now
      );
    }
  }

  /**
   * 为指定批注绑定标签（自动去除前导 `#` 并同步写入全局标签定义表）。
   * @param uuid 批注 UUID
   * @param tag 标签名称
   */
  public addTag(uuid: string, tag: string): void {
    const trimmed = tag.trim().replace(/^#+/, '');
    if (!trimmed) return;
    const now = Date.now();
    this.db.prepare(`
      INSERT OR IGNORE INTO tag_definitions (tag_name, created_at)
      VALUES (?, ?)
    `).run(trimmed, now);
    this.db.prepare(`
      INSERT OR IGNORE INTO annotation_tags (annotation_uuid, tag_name, created_at)
      VALUES (?, ?, ?)
    `).run(uuid, trimmed, now);
  }

  /**
   * 从指定批注移除标签关联（不删除全局标签定义）。
   * @param uuid 批注 UUID
   * @param tag 标签名称
   */
  public removeTag(uuid: string, tag: string): void {
    const trimmed = tag.trim().replace(/^#+/, '');
    this.db.prepare(`
      DELETE FROM annotation_tags WHERE annotation_uuid = ? AND tag_name = ?
    `).run(uuid, trimmed);
  }

  /**
   * 在全局标签定义表中创建标签（幂等）。
   * @param tag 标签名称
   */
  public createGlobalTag(tag: string): void {
    const trimmed = tag.trim().replace(/^#+/, '');
    if (!trimmed) return;
    this.db.prepare(`
      INSERT OR IGNORE INTO tag_definitions (tag_name, created_at)
      VALUES (?, ?)
    `).run(trimmed, Date.now());
  }

  /**
   * 在事务内重命名全局标签，并同步迁移所有批注上的旧标签关联。
   * @param oldTag 原标签名
   * @param newTag 新标签名
   */
  public renameGlobalTag(oldTag: string, newTag: string): void {
    const cleanOld = oldTag.trim().replace(/^#+/, '');
    const cleanNew = newTag.trim().replace(/^#+/, '');
    if (!cleanOld || !cleanNew || cleanOld === cleanNew) return;

    const now = Date.now();
    const tx = this.db.transaction(() => {
      this.db.prepare(`
        INSERT OR IGNORE INTO tag_definitions (tag_name, created_at)
        VALUES (?, ?)
      `).run(cleanNew, now);

      this.db.prepare(`
        DELETE FROM tag_definitions WHERE tag_name = ?
      `).run(cleanOld);

      this.db.prepare(`
        INSERT OR IGNORE INTO annotation_tags (annotation_uuid, tag_name, created_at)
        SELECT annotation_uuid, ?, created_at FROM annotation_tags WHERE tag_name = ?
      `).run(cleanNew, cleanOld);

      this.db.prepare(`
        DELETE FROM annotation_tags WHERE tag_name = ?
      `).run(cleanOld);
    });
    tx();
  }

  /**
   * 在事务内删除全局标签定义及其在所有批注上的关联记录。
   * @param tag 待删除的标签名称
   */
  public deleteGlobalTag(tag: string): void {
    const clean = tag.trim().replace(/^#+/, '');
    if (!clean) return;
    const tx = this.db.transaction(() => {
      this.db.prepare(`DELETE FROM tag_definitions WHERE tag_name = ?`).run(clean);
      this.db.prepare(`DELETE FROM annotation_tags WHERE tag_name = ?`).run(clean);
    });
    tx();
  }

  /**
   * 查询单条批注关联的所有标签列表（按添加顺序排列）。
   * @param uuid 批注 UUID
   * @returns 标签名数组
   */
  public getTagsForAnnotation(uuid: string): string[] {
    const rows = this.db.prepare(`
      SELECT tag_name as tag FROM annotation_tags WHERE annotation_uuid = ? ORDER BY created_at ASC, rowid ASC
    `).all(uuid) as { tag: string }[];
    return rows.map(r => r.tag);
  }

  /**
   * 批量查询全库批注的标签关联并按 UUID 分组，消除 N+1 查询瓶颈。
   * @returns 以批注 UUID 为键、标签数组为值的映射表
   */
  public getAllTagsGrouped(): Map<string, string[]> {
    const rows = this.db.prepare(`
      SELECT annotation_uuid as uuid, tag_name as tag
      FROM annotation_tags
      ORDER BY created_at ASC, rowid ASC
    `).all() as { uuid: string; tag: string }[];

    const map = new Map<string, string[]>();
    for (const r of rows) {
      let list = map.get(r.uuid);
      if (!list) {
        list = [];
        map.set(r.uuid, list);
      }
      list.push(r.tag);
    }
    return map;
  }

  /**
   * 获取全库所有可用标签（合并全局标签定义表与批注关联表并去重排序）。
   * @returns 按字典序排列的标签名数组
   */
  public getAllTags(): string[] {
    const rows = this.db.prepare(`
      SELECT tag_name as tag FROM tag_definitions
      UNION
      SELECT DISTINCT tag_name as tag FROM annotation_tags
      ORDER BY tag ASC
    `).all() as { tag: string }[];
    return rows.map(r => r.tag);
  }

  /**
   * 读取持久化应用设置项。
   * @param key 设置键名
   * @returns 设置值字符串；不存在时返回 `null`
   */
  public getSetting(key: string): string | null {
    const row = this.db.prepare('SELECT setting_value FROM app_settings WHERE setting_key = ?').get(key) as { setting_value: string } | undefined;
    return row ? row.setting_value : null;
  }

  /**
   * 写入或更新持久化应用设置项。
   * @param key 设置键名
   * @param value 设置值字符串
   */
  public setSetting(key: string, value: string): void {
    this.db.prepare(`
      INSERT INTO app_settings (setting_key, setting_value)
      VALUES (?, ?)
      ON CONFLICT(setting_key) DO UPDATE SET setting_value = ?
    `).run(key, value, value);
  }

  /**
   * 关闭 SQLite 数据库连接，释放文件句柄。
   */
  public close(): void {
    this.db.close();
  }
}
