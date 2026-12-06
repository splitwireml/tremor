import { LINKS, mediaUrl } from '../lib/media';

const FOOTER_LINKS = [
  { label: 'GitHub', href: LINKS.repo },
  { label: 'Releases', href: LINKS.releases },
  { label: 'Homebrew Cask', href: LINKS.cask },
  { label: 'Issues', href: LINKS.issues },
] as const;

export function Footer() {
  return (
    <footer className="border-t border-white/10 py-10">
      <div className="mx-auto flex max-w-7xl flex-col items-start justify-between gap-6 px-4 sm:flex-row sm:items-center sm:px-6 lg:px-8">
        <div className="flex items-center gap-3 text-sm text-slate-400">
          <img
            src={mediaUrl('TremorIcon.svg')}
            alt=""
            width={18}
            height={18}
            className="h-4 w-4 brightness-0 invert opacity-80"
          />
          <span className="font-medium text-slate-200">Tremor for macOS</span>
          <span>MIT License</span>
        </div>

        <nav aria-label="Footer" className="flex flex-wrap items-center gap-6 text-sm text-slate-400">
          {FOOTER_LINKS.map((item) => (
            <a
              key={item.label}
              href={item.href}
              target="_blank"
              rel="noreferrer"
              className="transition-colors hover:text-slate-100 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400 rounded-md px-1 py-0.5"
            >
              {item.label}
            </a>
          ))}
        </nav>
      </div>
    </footer>
  );
}
