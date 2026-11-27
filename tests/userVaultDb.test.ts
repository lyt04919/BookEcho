import { describe, it, expect, beforeEach, afterEach } from 'vitest';
import fs from 'fs';
import path from 'path';
import os from 'os';
import { UserVaultDb } from '../electron/services/userVaultDb';

describe('UserVaultDb & Secondary Annotations', () => {
  let tempDir: string;
  let vaultDbPath: string;
  let vault: UserVaultDb;

  beforeEach(() => {
    tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bookecho-vault-'));
    vaultDbPath = path.join(tempDir, 'user_vault.sqlite');
    vault = new UserVaultDb(vaultDbPath);
  });

  afterEach(() => {
    vault.close();
    fs.rmSync(tempDir, { recursive: true, force: true });
  });

  it('should initialize tables and default color semantics', () => {
    const semantics = vault.getColorSemantics();
    expect(semantics.length).toBe(6);
    const yellow = semantics.find(s => s.colorKey === 'yellow');
    expect(yellow?.label).toBe('核心论点');
    expect(yellow?.hexColor).toBe('#F5A623');
  });

  it('should update color semantic label and optional hex color', () => {
    vault.updateColorSemantic('yellow', '核心命题');
    let semantics = vault.getColorSemantics();
    let yellow = semantics.find(s => s.colorKey === 'yellow');
    expect(yellow?.label).toBe('核心命题');
    expect(yellow?.hexColor).toBe('#F5A623');

    vault.updateColorSemantic('green', '方法拆解', '#2E7D32');
    semantics = vault.getColorSemantics();
    const green = semantics.find(s => s.colorKey === 'green');
    expect(green?.label).toBe('方法拆解');
    expect(green?.hexColor).toBe('#2E7D32');

    // Empty label should be ignored cleanly
    vault.updateColorSemantic('yellow', '   ');
    yellow = vault.getColorSemantics().find(s => s.colorKey === 'yellow');
    expect(yellow?.label).toBe('核心命题');
  });

  it('should persist manually edited resolvedChapter on annotation meta', () => {
    vault.updateAnnotationMeta('anno-chap', { resolvedChapter: '第三章 复利效应' });
    const meta = vault.getAnnotationMeta('anno-chap');
    expect(meta?.resolvedChapter).toBe('第三章 复利效应');
  });

  it('should manage custom notes, starred status, and tags', () => {
    vault.updateAnnotationMeta('anno-1', { customNote: '我的深度思考', isStarred: true });
    vault.addTag('anno-1', '心理学');
    vault.addTag('anno-1', '思维模型');

    const meta = vault.getAnnotationMeta('anno-1');
    expect(meta?.customNote).toBe('我的深度思考');
    expect(meta?.isStarred).toBe(true);

    const tags = vault.getTagsForAnnotation('anno-1');
    expect(tags).toContain('心理学');
    expect(tags).toContain('思维模型');

    const allTags = vault.getAllTags();
    expect(allTags).toEqual(['心理学', '思维模型']);

    vault.removeTag('anno-1', '心理学');
    expect(vault.getTagsForAnnotation('anno-1')).toEqual(['思维模型']);

    // Test batch extraction functions to prevent N+1 queries
    const allMetas = vault.getAllAnnotationMetas();
    expect(allMetas.get('anno-1')?.customNote).toBe('我的深度思考');
    expect(allMetas.get('anno-1')?.isStarred).toBe(true);

    const groupedTags = vault.getAllTagsGrouped();
    expect(groupedTags.get('anno-1')).toEqual(['思维模型']);
  });

  it('should strip leading hash when adding tags and ignore empty tags', () => {
    vault.addTag('anno-tag', '#读书笔记');
    vault.addTag('anno-tag', '   ');
    expect(vault.getTagsForAnnotation('anno-tag')).toEqual(['读书笔记']);
  });

  it('should manage app settings', () => {
    expect(vault.getSetting('theme')).toBeNull();
    vault.setSetting('theme', 'dark');
    expect(vault.getSetting('theme')).toBe('dark');
    vault.setSetting('theme', 'light');
    expect(vault.getSetting('theme')).toBe('light');
  });
});
