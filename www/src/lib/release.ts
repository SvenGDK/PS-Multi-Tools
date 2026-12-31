import { repository, version } from './site';

export type System = 'windows' | 'linux' | 'macos' | 'freebsd' | 'android' | 'ios';

export interface ReleaseFile {
  name: string;
  address: string;
  size: number;
  sha256: string | undefined;
}

export interface Release {
  version: string;
  date: Date | undefined;
  /** Files by the end of their names: win-x64, linux-x64, osx-arm64, osx-x64, android, ios. */
  files: Map<string, ReleaseFile>;
  /** Archives with emulators, in the same way. Not every release has them. */
  emulators: Map<string, ReleaseFile>;
}

export const releasesPage = `${repository}/releases`;
export const systemNames: Record<System, string> = { windows: 'Windows', linux: 'Linux', macos: 'macOS', freebsd: 'FreeBSD', android: 'Android', ios: 'iOS' };

/** The systems of a release. Version 17.0.0 has no apps yet. */
export const systemsOf = (release: Release): System[] => ['windows', 'linux', 'macos', 'freebsd', ...(['android', 'ios'] as const).filter((app) => release.files.has(app))];

/** Programs that sign the app for iOS with the account of the visitor and install it. */
export const signers = [['Sideloadly', 'https://sideloadly.io'], ['AltStore', 'https://altstore.io'], ['SideStore', 'https://sidestore.io']] as const;

/** What a system needs. FreeBSD runs the program for Linux. */
export const filesOf: Record<System, { target: string; label?: string }[]> = {
  windows: [{ target: 'win-x64' }],
  linux: [{ target: 'linux-x64' }],
  macos: [{ target: 'osx-arm64', label: 'Apple Silicon' }, { target: 'osx-x64', label: 'Intel' }],
  freebsd: [{ target: 'linux-x64' }],
  android: [{ target: 'android' }],
  ios: [{ target: 'ios' }],
};

interface Answer {
  tag_name: string;
  published_at: string;
  assets: { name: string; browser_download_url: string; size: number; digest?: string | null }[];
}

/** The newest release on GitHub. Without an answer, or while it is older than this website, the buttons open the page with all releases. */
async function load(): Promise<Release> {
  const nothing: Release = { version, date: undefined, files: new Map(), emulators: new Map() };
  try {
    const token = process.env['GITHUB_TOKEN'];
    const answer = await fetch(`https://api.github.com/repos/${new URL(repository).pathname.slice(1)}/releases/latest`, {
      headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'psmulti.tools', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
      signal: AbortSignal.timeout(15_000),
    });
    if (!answer.ok) throw new Error(`GitHub answered with ${answer.status}`);
    const release = (await answer.json()) as Answer;
    const files = new Map<string, ReleaseFile>(), emulators = new Map<string, ReleaseFile>();
    for (const asset of release.assets) {
      const target = /(win-x64|linux-x64|osx-x64|osx-arm64)(?=\.zip$)|android(?=\.apk$)|ios(?=\.ipa$)/.exec(asset.name)?.[0];
      if (target) (asset.name.includes('Emulators') ? emulators : files).set(target, { name: asset.name, address: asset.browser_download_url, size: asset.size, sha256: asset.digest?.replace('sha256:', '') });
    }
    if (files.size === 0) return nothing;
    return { version: release.tag_name.replace(/^v/, ''), date: new Date(release.published_at), files, emulators };
  } catch (error) {
    console.warn(`The newest release is not known: ${error instanceof Error ? error.message : error}`);
    return nothing;
  }
}

let current: Promise<Release> | undefined;
export const newestRelease = () => (current ??= load());
