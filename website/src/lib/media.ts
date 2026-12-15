export function mediaUrl(path: string): string {
  const clean = path.replace(/^\/+/, '');
  return `${import.meta.env.BASE_URL}media/${clean}`;
}

export const LINKS = {
  repo: 'https://github.com/splitwireml/tremor',
  releases: 'https://github.com/splitwireml/tremor/releases/latest',
  latestReleaseApi: 'https://api.github.com/repos/splitwireml/tremor/releases/latest',
  directZip: 'https://github.com/splitwireml/tremor/releases/download/v0.1.0/Tremor-0.1.0-macos.zip',
  cask: 'https://github.com/splitwireml/tremor/blob/main/Casks/tremor.rb',
  issues: 'https://github.com/splitwireml/tremor/issues',
  rawVideo: 'https://github.com/splitwireml/tremor/raw/main/promo/tremor-explainer-30s.mp4',
  troubleshooting: 'https://github.com/splitwireml/tremor#already-tried-installing--hit-an-error',
} as const;
