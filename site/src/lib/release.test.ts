import { expect, test } from 'bun:test';
import { parse } from './release';

const image = (version: string) => ({
  name: `DrivePrep-${version}.dmg`,
  browser_download_url: `https://github.com/shakedex/DrivePrep/releases/download/v${version}/DrivePrep-${version}.dmg`,
});
const feed = { name: 'appcast.xml', browser_download_url: 'https://github.com/x' };

test('the page follows the release', () => {
  expect(parse({ tag_name: 'v2027.1.3', assets: [feed, image('2027.1.3')] }))
    .toEqual({ version: '2027.1.3', image: image('2027.1.3').browser_download_url });
});

test('nothing is built without the right disk image', () => {
  expect(() => parse({ tag_name: 'v2027.1.3', assets: [feed] })).toThrow('no disk image');
  expect(() => parse({ tag_name: 'v2027.1.3', assets: [image('2026.12.0')] })).toThrow('no disk image');
  expect(() => parse({ tag_name: 'v2027.1.3', assets: [{ ...image('2027.1.3'), browser_download_url: 'https://example.com/a.dmg' }] }))
    .toThrow('no disk image');
  expect(() => parse({ tag_name: 'v2027.1.3' })).toThrow('no disk image');
});

test('something that is not a release is refused', () => {
  expect(() => parse({})).toThrow('Not a DrivePrep release');
  expect(() => parse({ tag_name: 'nightly', assets: [] })).toThrow('Not a DrivePrep release');
});

test('a build for a new release refuses the one before it', () => {
  const reply = { tag_name: 'v2026.12.0', assets: [image('2026.12.0')] };
  expect(() => parse(reply, '2027.1.0')).toThrow('GitHub still says 2026.12.0');
  expect(parse(reply, '2026.12.0').version).toBe('2026.12.0');
});
