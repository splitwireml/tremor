import { useState } from 'react';
import { motion } from 'motion/react';
import { Check, Copy, DownloadSimple, ArrowSquareOut, TerminalWindow } from '@phosphor-icons/react';
import { LINKS } from '../lib/media';
import { useDownloadUrl } from '../lib/useDownloadUrl';

type InstallTab = 'app' | 'homebrew' | 'direct' | 'source';

const HOMEBREW_CMD = `brew install --cask splitwireml/tap/tremor\nopen -a Tremor`;
const HOMEBREW_FIX_CMD = `brew update\nbrew trust splitwireml/tap 2>/dev/null || true\nbrew reinstall --cask --force splitwireml/tap/tremor\nopen -a Tremor`;
const QUARANTINE_CMD = `xattr -dr com.apple.quarantine /Applications/Tremor.app\nopen -a Tremor`;
const SOURCE_CMD = `git clone https://github.com/splitwireml/tremor.git\ncd tremor\n./scripts/install-local.sh\nopen -a Tremor`;

function CodeBlock({
  code,
  label,
}: {
  code: string;
  label: string;
}) {
  const [copied, setCopied] = useState(false);
  const [copyError, setCopyError] = useState(false);

  async function handleCopy() {
    try {
      if (!navigator.clipboard) {
        throw new Error('Clipboard unavailable');
      }
      await navigator.clipboard.writeText(code);
      setCopyError(false);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    } catch {
      setCopyError(true);
      setTimeout(() => setCopyError(false), 3000);
    }
  }

  return (
    <div className="rounded-xl border border-white/10 bg-[#05080F] p-4 sm:p-5">
      <div className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between sm:gap-4">
        <pre className="w-full overflow-x-auto font-mono text-xs leading-6 text-slate-100 sm:text-sm">
          <code>{code}</code>
        </pre>

        <button
          type="button"
          onClick={handleCopy}
          aria-label={`Copy ${label} commands`}
          className="inline-flex w-fit shrink-0 items-center gap-1.5 self-end sm:self-auto rounded-full border border-white/15 bg-white/[0.04] px-3 py-1.5 text-xs font-medium text-slate-200 transition-all hover:border-white/30 hover:text-white active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400 whitespace-nowrap"
        >
          {copied ? (
            <>
              <Check size={14} weight="bold" className="text-emerald-400" />
              <span className="text-emerald-300">Copied</span>
            </>
          ) : (
            <>
              <Copy size={14} weight="bold" />
              <span>Copy</span>
            </>
          )}
        </button>
      </div>
      <div className="sr-only" aria-live="polite">
        {copied ? 'Commands copied to clipboard.' : copyError ? 'Select and copy the commands manually.' : ''}
      </div>
      {copyError && (
        <p className="mt-2 text-xs text-amber-300">
          Clipboard permission unavailable. Please select and copy the commands above.
        </p>
      )}
    </div>
  );
}

export function InstallSection() {
  const [tab, setTab] = useState<InstallTab>('app');
  const download = useDownloadUrl();
  const [showFix, setShowFix] = useState(false);

  return (
    <section id="install" className="py-20 sm:py-28">
      <div className="mx-auto max-w-4xl px-4 sm:px-6 lg:px-8">
        <motion.div
          initial={{ opacity: 0, y: 18 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, amount: 0.2 }}
          transition={{ type: 'spring', stiffness: 120, damping: 22 }}
          className="text-center"
        >
          <p className="font-mono text-[11px] font-medium uppercase tracking-[0.18em] text-emerald-400">
            FREE AND OPEN SOURCE · MIT LICENSE
          </p>
          <h2 className="mt-3 text-3xl font-semibold tracking-[-0.03em] text-slate-50 sm:text-5xl">
            Install Tremor in seconds.
          </h2>
          <p className="mt-3 text-base text-slate-300">
            Requires macOS 13 Ventura or newer on Apple Silicon or Intel.
          </p>
        </motion.div>

        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, amount: 0.15 }}
          transition={{ type: 'spring', stiffness: 110, damping: 22 }}
          className="mt-10 rounded-2xl border border-white/10 bg-[#0A111F] p-5 sm:p-8 shadow-2xl"
        >
          <div
            role="tablist"
            aria-label="Installation methods"
            className="inline-flex max-w-full flex-wrap items-center gap-1 rounded-full border border-white/10 bg-[#05080F] p-1"
          >
            {(
              [
                ['app', 'Download app'],
                ['homebrew', 'Homebrew'],
                ['direct', 'Direct .zip'],
                ['source', 'From Source'],
              ] as const
            ).map(([id, label]) => {
              const selected = tab === id;
              return (
                <button
                  key={id}
                  role="tab"
                  type="button"
                  aria-selected={selected}
                  onClick={() => setTab(id)}
                  className={`rounded-full px-3 py-1.5 text-xs font-medium transition-all active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400 whitespace-nowrap sm:px-4 ${
                    selected
                      ? 'bg-emerald-500 text-[#04120D] font-semibold'
                      : 'text-slate-300 hover:text-white'
                  }`}
                >
                  {label}
                </button>
              );
            })}
          </div>

          <div className="mt-6">
            {tab === 'app' && (
              <div className="space-y-5">
                <a
                  href={download.url}
                  className="inline-flex items-center gap-2 rounded-full bg-emerald-500 px-5 py-2.5 text-sm font-semibold text-[#04120D] transition-all hover:bg-emerald-400 active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-300 whitespace-nowrap"
                >
                  <DownloadSimple size={16} weight="bold" />
                  <span>Download Tremor for Mac</span>
                </a>
                <ol className="list-decimal space-y-1.5 pl-5 text-sm text-slate-300">
                  <li>
                    {download.isDmg
                      ? 'Open Tremor.dmg and drag Tremor into Applications.'
                      : 'Open the downloaded file and move Tremor into Applications.'}
                  </li>
                  <li>Open Tremor from Applications.</li>
                  <li>
                    If macOS says &ldquo;Tremor&rdquo; Not Opened, go to System Settings &rarr; Privacy &amp; Security and click Open Anyway.
                  </li>
                </ol>
              </div>
            )}

            {tab === 'homebrew' && (
              <div>
                <CodeBlock code={HOMEBREW_CMD} label="Homebrew install" />
                <p className="mt-4 text-sm leading-relaxed text-slate-400">
                  Using the qualified <code className="font-mono text-slate-200">splitwireml/tap/tremor</code> cask automatically taps, trusts in Homebrew 7+, and clears macOS quarantine on install.
                </p>

                <button
                  type="button"
                  onClick={() => setShowFix((prev) => !prev)}
                  className="mt-4 inline-flex items-center gap-1.5 text-xs font-medium text-emerald-400 transition-colors hover:text-emerald-300 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400 rounded-md px-1 py-0.5"
                >
                  <TerminalWindow size={14} weight="bold" />
                  <span>
                    {showFix ? 'Hide untrusted tap or quarantine fix' : 'Already tried installing and hit an error?'}
                  </span>
                </button>

                {showFix && (
                  <div className="mt-3">
                    <CodeBlock code={HOMEBREW_FIX_CMD} label="Homebrew recovery" />
                  </div>
                )}
              </div>
            )}

            {tab === 'direct' && (
              <div className="space-y-5">
                <div className="flex flex-wrap items-center gap-3">
                  <a
                    href={LINKS.directZip}
                    className="inline-flex items-center gap-2 rounded-full bg-emerald-500 px-5 py-2.5 text-sm font-semibold text-[#04120D] transition-all hover:bg-emerald-400 active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-300 whitespace-nowrap"
                  >
                    <DownloadSimple size={16} weight="bold" />
                    <span>Download Tremor-0.1.0-macos.zip</span>
                  </a>

                  <a
                    href={LINKS.releases}
                    target="_blank"
                    rel="noreferrer"
                    className="inline-flex items-center gap-1.5 rounded-full border border-white/15 bg-white/[0.03] px-5 py-2.5 text-sm font-medium text-slate-200 transition-colors hover:border-white/30 hover:text-white whitespace-nowrap"
                  >
                    <span>All GitHub Releases</span>
                    <ArrowSquareOut size={15} weight="bold" />
                  </a>
                </div>

                <p className="text-sm text-slate-300">
                  Unzip, move <code className="font-mono text-slate-100">Tremor.app</code> into{' '}
                  <code className="font-mono text-slate-100">/Applications</code>, and clear macOS quarantine before first launch:
                </p>

                <CodeBlock code={QUARANTINE_CMD} label="quarantine clear" />
              </div>
            )}

            {tab === 'source' && (
              <div className="space-y-4">
                <p className="text-sm text-slate-300">
                  Requires Xcode Command Line Tools (<code className="font-mono text-slate-100">xcode-select --install</code>):
                </p>
                <CodeBlock code={SOURCE_CMD} label="build from source" />
              </div>
            )}
          </div>

          <div className="mt-6 border-t border-white/10 pt-5 text-sm text-slate-400">
            Having trouble installing?{' '}
            <a
              href={LINKS.troubleshooting}
              target="_blank"
              rel="noreferrer"
              className="inline-flex items-center gap-1 rounded-md font-medium text-emerald-400 transition-colors hover:text-emerald-300 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400"
            >
              <span>Check out the detailed troubleshooting guide on GitHub</span>
              <ArrowSquareOut size={14} weight="bold" />
            </a>
          </div>
        </motion.div>
      </div>
    </section>
  );
}
