// The releases the pages offer. They are read from GitHub while the site is built, so no version is written in the code.
// Without a real file to download the build stops, and the site that is online stays as it is.
export interface App {
  repo: string;
  type: string;
}
export const mac: App = { repo: 'shakedex/DrivePrep', type: 'dmg' };
export const windows: App = { repo: 'shakedex/DrivePrep-Windows', type: 'exe' };

export interface Release {
  version: string;
  file: string;
}

interface Reply {
  tag_name?: string;
  assets?: { name: string; browser_download_url: string }[];
}

export function parse({ repo, type }: App, { tag_name, assets }: Reply, expected?: string): Release {
  const version = tag_name?.match(/^v(20\d\d\.\d{1,2}\.\d+)$/)?.[1];
  if (!version) throw new Error(`Not a DrivePrep release: ${tag_name}`);
  if (expected && version !== expected) throw new Error(`GitHub still says ${version}, not ${expected}`);
  const name = `DrivePrep-${version}.${type}`;
  const file = assets?.find(asset => asset.name === name)?.browser_download_url;
  if (file !== `https://github.com/${repo}/releases/download/v${version}/${name}`) {
    throw new Error(`Release ${version} has no ${name}`);
  }
  return { version, file };
}

export async function latestRelease(app: App): Promise<Release> {
  const { GITHUB_TOKEN, RELEASE } = process.env;
  const reply = await fetch(`https://api.github.com/repos/${app.repo}/releases/latest`, {
    headers: {
      Accept: 'application/vnd.github+json',
      'User-Agent': 'driveprep-site',
      ...(GITHUB_TOKEN && { Authorization: `Bearer ${GITHUB_TOKEN}` }),
    },
    signal: AbortSignal.timeout(20_000),
  });
  if (!reply.ok) throw new Error(`GitHub did not give the latest release: ${reply.status}`);
  // The Mac app's release.sh says which version it has just published.
  return parse(app, await reply.json(), app === mac ? RELEASE : undefined);
}
