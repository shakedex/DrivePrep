// The release the page offers. It is read from GitHub while the site is built, so no version is written in the code.
// Without a real disk image the build stops, and the site that is online stays as it is.
const repo = 'shakedex/DrivePrep';

export interface Release {
  version: string;
  image: string;
}

interface Reply {
  tag_name?: string;
  assets?: { name: string; browser_download_url: string }[];
}

export function parse({ tag_name, assets }: Reply, expected?: string): Release {
  const version = tag_name?.match(/^v(20\d\d\.\d{1,2}\.\d+)$/)?.[1];
  if (!version) throw new Error(`Not a DrivePrep release: ${tag_name}`);
  // release.sh says which version it has just published.
  if (expected && version !== expected) throw new Error(`GitHub still says ${version}, not ${expected}`);
  const image = assets?.find(file => file.name === `DrivePrep-${version}.dmg`)?.browser_download_url;
  if (image !== `https://github.com/${repo}/releases/download/v${version}/DrivePrep-${version}.dmg`) {
    throw new Error(`Release ${version} has no disk image`);
  }
  return { version, image };
}

export async function latestRelease(): Promise<Release> {
  const { GITHUB_TOKEN, RELEASE } = process.env;
  const reply = await fetch(`https://api.github.com/repos/${repo}/releases/latest`, {
    headers: {
      Accept: 'application/vnd.github+json',
      'User-Agent': 'driveprep-site',
      ...(GITHUB_TOKEN && { Authorization: `Bearer ${GITHUB_TOKEN}` }),
    },
    signal: AbortSignal.timeout(20_000),
  });
  if (!reply.ok) throw new Error(`GitHub did not give the latest release: ${reply.status}`);
  return parse(await reply.json(), RELEASE);
}
