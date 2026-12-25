// CHANGELOG.md as the What's new page shows it. Work that is not released yet stays out.
export interface Version {
  version: string;
  month: string;
  text: string[];
  changes: string[];
}

const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

export function parse(changelog: string): Version[] {
  const versions = changelog.split(/^## /m).slice(1).flatMap(part => {
    const [heading, ...lines] = part.split(/\r?\n/).map(line => line.trim());
    if (heading === 'Unreleased') return [];
    const [, year, month] = heading.match(/^(20\d\d)\.(\d{1,2})\.\d+$/) ?? [];
    if (!months[Number(month) - 1]) throw new Error(`Not a version in CHANGELOG.md: ${heading}`);
    return [{
      version: heading,
      month: `${months[Number(month) - 1]} ${year}`,
      text: lines.filter(line => line && !line.startsWith('- ')),
      changes: lines.filter(line => line.startsWith('- ')).map(line => line.slice(2)),
    }];
  });
  if (!versions.length) throw new Error('CHANGELOG.md has no released version');
  return versions;
}
