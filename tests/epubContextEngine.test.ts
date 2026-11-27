import { describe, it, expect, beforeEach, afterEach } from 'vitest';
import fs from 'fs';
import path from 'path';
import os from 'os';
import {
  createMockEpubDirectory,
  createMockEpubZip,
  createMockEpub2WithNcx
} from './fixtures/mockEpubGenerator';
import { EpubContextEngine } from '../electron/services/epubContextEngine';

describe('EpubContextEngine & Paragraph Context Extractor', () => {
  let tempDir: string;
  let epubPath: string;
  let engine: EpubContextEngine;

  beforeEach(() => {
    tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bookecho-epub-'));
    epubPath = createMockEpubDirectory(tempDir);
    engine = new EpubContextEngine();
  });

  afterEach(() => {
    fs.rmSync(tempDir, { recursive: true, force: true });
  });

  it('should resolve chapter title and sortIndex from EPUB CFI', () => {
    const result = engine.resolveChapter(epubPath, 'epubcfi(/6/2[chapter1]!/4/2/6/1:0)');
    expect(result.chapterTitle).toBe('第一章：直觉与理性');
    expect(result.sortIndex).toBeGreaterThan(0);
  });

  it('should extract before, current, and after paragraphs around the highlight', () => {
    const selectedText = '系统1的运行是无意识且快速的';
    const context = engine.extractParagraphContext(
      epubPath,
      'epubcfi(/6/2[chapter1]!/4/2/6/1:0)',
      selectedText
    );

    expect(context.available).toBe(true);
    expect(context.chapterTitle).toBe('第一章：直觉与理性');
    expect(context.currentParagraph).toContain('系统1的运行是无意识且快速的');
    expect(context.beforeParagraphs.length).toBeGreaterThanOrEqual(1);
    expect(context.beforeParagraphs[context.beforeParagraphs.length - 1]).toContain('心理学研究表明');
    expect(context.afterParagraphs[0]).toContain('相比之下，系统2则需要调动注意力');
  });

  it('should support zip-compressed epub archives', () => {
    const zipEpubPath = createMockEpubZip(tempDir);
    const chapter = engine.resolveChapter(zipEpubPath, 'epubcfi(/6/2[chapter1]!/4/2/6/1:0)');
    expect(chapter.chapterTitle).toBe('第一章：直觉与理性');

    const context = engine.extractParagraphContext(
      zipEpubPath,
      'epubcfi(/6/2[chapter1]!/4/2/6/1:0)',
      '系统1的运行是无意识且快速的'
    );
    expect(context.available).toBe(true);
    expect(context.currentParagraph).toContain('系统1的运行是无意识且快速的');
    expect(context.beforeParagraphs.length).toBeGreaterThanOrEqual(1);
    expect(context.afterParagraphs.length).toBeGreaterThanOrEqual(1);
  });

  it('should gracefully handle non-existent or DRM files', () => {
    const context = engine.extractParagraphContext('/non/existent/path.epub', 'cfi', 'text');
    expect(context.available).toBe(false);
    expect(context.reason).toBe('FILE_NOT_DOWNLOADED');
  });

  it('should handle missing container or missing OPF gracefully', () => {
    const emptyDir = path.join(tempDir, 'empty.epub');
    fs.mkdirSync(emptyDir, { recursive: true });
    const context = engine.extractParagraphContext(emptyDir, 'cfi', 'text');
    expect(context.available).toBe(false);
    expect(context.reason).toBe('DRM_PROTECTED');

    const chapter = engine.resolveChapter(emptyDir, 'cfi');
    expect(chapter.chapterTitle).toBe('正文');
    expect(chapter.sortIndex).toBe(0);
  });

  it('should handle text not found gracefully', () => {
    const context = engine.extractParagraphContext(
      epubPath,
      'epubcfi(/6/2[chapter1]!/4/2/6/1:0)',
      '不存在的某段文字完全找不到'
    );
    expect(context.available).toBe(false);
    expect(context.reason).toBe('NOT_FOUND');
  });

  it('should return NOT_FOUND when selectedText is empty or whitespace-only', () => {
    const emptyContext = engine.extractParagraphContext(
      epubPath,
      'epubcfi(/6/2[chapter1]!/4/2/6/1:0)',
      ''
    );
    expect(emptyContext.available).toBe(false);
    expect(emptyContext.reason).toBe('NOT_FOUND');

    const whitespaceContext = engine.extractParagraphContext(
      epubPath,
      'epubcfi(/6/2[chapter1]!/4/2/6/1:0)',
      '   \n\t  '
    );
    expect(whitespaceContext.available).toBe(false);
    expect(whitespaceContext.reason).toBe('NOT_FOUND');
  });

  it('should correctly resolve chapter titles in EPUB 2 NCX with multiple navPoints', () => {
    const ncxEpubPath = createMockEpub2WithNcx(tempDir);

    // Spine index 0 (ch01.html)
    const chap1 = engine.resolveChapter(ncxEpubPath, 'epubcfi(/6/2[chap1]!/4/2)');
    expect(chap1.chapterTitle).toBe('第一章：直觉与理性');

    // Spine index 1 (ch02.html) -> step 4 corresponds to index 1
    const chap2 = engine.resolveChapter(ncxEpubPath, 'epubcfi(/6/4[chap2]!/4/2)');
    expect(chap2.chapterTitle).toBe('第二章：启发与偏见');
  });

  it('should extract cover image as data URL from directory and zip epubs', () => {
    const coverDir = engine.extractCover(epubPath);
    expect(coverDir).not.toBeNull();
    expect(coverDir).toMatch(/^data:image\/jpeg;base64,/);

    const zipEpubPath = createMockEpubZip(tempDir);
    const coverZip = engine.extractCover(zipEpubPath);
    expect(coverZip).not.toBeNull();
    expect(coverZip).toMatch(/^data:image\/jpeg;base64,/);
  });

  it('should decode HTML typography entities and preserve nested paragraphs inside li/blockquote', () => {
    const nestedEpub = path.join(tempDir, 'nested.epub');
    fs.mkdirSync(path.join(nestedEpub, 'META-INF'), { recursive: true });
    fs.mkdirSync(path.join(nestedEpub, 'OEBPS', 'images'), { recursive: true });
    fs.writeFileSync(
      path.join(nestedEpub, 'META-INF', 'container.xml'),
      `<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>`
    );
    fs.writeFileSync(
      path.join(nestedEpub, 'OEBPS', 'content.opf'),
      `<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata/><manifest><item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/><item id="cov" href="images/my%20cover.png" properties="cover-image" media-type="image/png"/></manifest><spine><itemref idref="c1"/></spine></package>`
    );
    fs.writeFileSync(path.join(nestedEpub, 'OEBPS', 'images', 'my cover.png'), Buffer.from('pngbytes'));
    fs.writeFileSync(
      path.join(nestedEpub, 'OEBPS', 'ch1.xhtml'),
      `<html><body><ul><li><p>&ldquo;第一条嵌套引用&rdquo;&mdash;&mdash;前半句</p><p>第二段嵌套说明&#8230;后半句</p></li></ul><blockquote><p>引用后的结语</p></blockquote></body></html>`
    );

    const ctx = engine.extractParagraphContext(nestedEpub, 'epubcfi(/6/2[c1]!/4/2)', '第二段嵌套说明…后半句');
    expect(ctx.available).toBe(true);
    expect(ctx.beforeParagraphs.some(p => p.includes('“第一条嵌套引用”——前半句'))).toBe(true);
    expect(ctx.currentParagraph).toContain('第二段嵌套说明…后半句');
    expect(ctx.afterParagraphs.some(p => p.includes('引用后的结语'))).toBe(true);

    // URL-encoded cover href should decode cleanly
    const cover = engine.extractCover(nestedEpub);
    expect(cover).toMatch(/^data:image\/png;base64,/);

    // Missing OPF/DRM returns resolved: false
    const noOpf = engine.resolveChapter(path.join(tempDir, 'missing.epub'), 'epubcfi(/6/2!/4/2)');
    expect(noOpf.resolved).toBe(false);
  });
});
