import { expect, test } from 'bun:test';
import { mac, parse, windows } from './release';

const image = (version: string) => ({
  name: `DrivePrep-${version}.dmg`,
  browser_download_url: `https://github.com/shakedex/DrivePrep/releases/download/v${version}/DrivePrep-${version}.dmg`,
});
const feed = { name: 'appcast.xml', browser_download_url: 'https://github.com/x' };

test('the page follows the release', () => {
  expect(parse(mac, { tag_name: 'v2027.1.3', assets: [feed, image('2027.1.3')] }))
    .toEqual({ version: '2027.1.3', file: image('2027.1.3').browser_download_url });
});

test('nothing is built without the right disk image', () => {
  expect(() => parse(mac, { tag_name: 'v2027.1.3', assets: [feed] })).toThrow('has no DrivePrep-2027.1.3.dmg');
  expect(() => parse(mac, { tag_name: 'v2027.1.3', assets: [image('2026.12.0')] })).toThrow('has no DrivePrep-2027.1.3.dmg');
  expect(() => parse(mac, { tag_name: 'v2027.1.3', assets: [{ ...image('2027.1.3'), browser_download_url: 'https://example.com/a.dmg' }] }))
    .toThrow('has no DrivePrep-2027.1.3.dmg');
  expect(() => parse(mac, { tag_name: 'v2027.1.3' })).toThrow('has no DrivePrep-2027.1.3.dmg');
});

test('each app has its own file', () => {
  const installer = {
    name: 'DrivePrep-2027.1.3.exe',
    browser_download_url: 'https://github.com/shakedex/DrivePrep-Windows/releases/download/v2027.1.3/DrivePrep-2027.1.3.exe',
  };
  expect(parse(windows, { tag_name: 'v2027.1.3', assets: [feed, installer] }).file).toBe(installer.browser_download_url);
  expect(() => parse(windows, { tag_name: 'v2027.1.3', assets: [image('2027.1.3')] })).toThrow('has no DrivePrep-2027.1.3.exe');
  expect(() => parse(mac, { tag_name: 'v2027.1.3', assets: [installer] })).toThrow('has no DrivePrep-2027.1.3.dmg');
});

test('something that is not a release is refused', () => {
  expect(() => parse(mac, {})).toThrow('Not a DrivePrep release');
  expect(() => parse(mac, { tag_name: 'nightly', assets: [] })).toThrow('Not a DrivePrep release');
});

test('a build for a new release refuses the one before it', () => {
  const reply = { tag_name: 'v2026.12.0', assets: [image('2026.12.0')] };
  expect(() => parse(mac, reply, '2027.1.0')).toThrow('GitHub still says 2026.12.0');
  expect(parse(mac, reply, '2026.12.0').version).toBe('2026.12.0');
});
