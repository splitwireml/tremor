import { useEffect, useState } from 'react';
import { LINKS } from './media';

type Asset = { name: string; browser_download_url: string };

/**
 * Direct download URL for the newest release: the .dmg when the release has one,
 * otherwise the -macos.zip, otherwise the releases page. Starts on the releases page
 * so the button always works, even before (or without) the API answer.
 */
export function useDownloadUrl(): { url: string; isDmg: boolean } {
  const [state, setState] = useState<{ url: string; isDmg: boolean }>({ url: LINKS.releases, isDmg: false });

  useEffect(() => {
    let cancelled = false;
    fetch(LINKS.latestReleaseApi, { headers: { Accept: 'application/vnd.github+json' } })
      .then((res) => (res.ok ? res.json() : Promise.reject(new Error(String(res.status)))))
      .then((release: { assets?: Asset[] }) => {
        const assets = release.assets ?? [];
        const dmg = assets.find((a) => a.name.endsWith('.dmg'));
        const zip = assets.find((a) => a.name.endsWith('-macos.zip'));
        const pick = dmg ?? zip;
        if (!cancelled && pick && pick.browser_download_url.startsWith('https://github.com/splitwireml/tremor/releases/download/')) {
          setState({ url: pick.browser_download_url, isDmg: Boolean(dmg) });
        }
      })
      .catch(() => {
        /* keep the releases page link */
      });
    return () => {
      cancelled = true;
    };
  }, []);

  return state;
}
