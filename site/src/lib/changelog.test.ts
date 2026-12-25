import { expect, test } from 'bun:test';
import { parse } from './changelog';

test('every released version is shown, newest first as written', () => {
  expect(parse('# Changelog\n\n## Unreleased\n\n- Not yet\n\n## 2027.1.0\n\n- Faster\n- Smaller\n\n## 2026.12.0\r\n\r\nThe first public version.\r\n\r\n- Format\r\n')).toEqual([
    { version: '2027.1.0', month: 'January 2027', text: [], changes: ['Faster', 'Smaller'] },
    { version: '2026.12.0', month: 'December 2026', text: ['The first public version.'], changes: ['Format'] },
  ]);
});

test('a changelog that cannot be read stops the build', () => {
  expect(() => parse('# Changelog\n\n## Soon\n\n- x')).toThrow('Not a version');
  expect(() => parse('# Changelog\n\n## 2026.13.0\n\n- x')).toThrow('Not a version');
  expect(() => parse('# Changelog\n\n## Unreleased\n\n- x')).toThrow('no released version');
});
