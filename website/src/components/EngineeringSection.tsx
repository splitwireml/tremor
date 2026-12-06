import { useState } from 'react';
import { AnimatePresence, motion } from 'motion/react';
import { CaretDown } from '@phosphor-icons/react';

const METRICS = [
  {
    value: '~18 MB',
    label: 'Resident memory',
    detail: 'Native AppKit and CoreGraphics runtime with no embedded browser or helper subprocesses.',
  },
  {
    value: '288 KB/hr',
    label: 'Default background usage',
    detail: 'Minimal 20-byte ICMP echo probes every second, dropping to 0 B when offline or asleep.',
  },
  {
    value: 'macOS 13+',
    label: 'Universal binary',
    detail: 'Runs natively on Apple Silicon and Intel Macs as an accessory app with zero Dock clutter.',
  },
  {
    value: 'SHA-256',
    label: 'Verified auto-updates',
    detail: 'Polls GitHub Releases with ETag caching, CryptoKit checksums, and strict codesign verification.',
  },
] as const;

const CADENCES = [
  { mode: 'ICMP 1.0s (default)', payload: '20 B echo (~80 B wire)', usage: '~288 KB/hr (~4.8 KB/min)' },
  { mode: 'ICMP 2.0s', payload: '20 B echo (~80 B wire)', usage: '~144 KB/hr (~2.4 KB/min)' },
  { mode: 'ICMP 0.5s', payload: '20 B echo (~80 B wire)', usage: '~576 KB/hr (~9.6 KB/min)' },
  { mode: 'Offline or Sleep', payload: 'Auto-suspended via NWPathMonitor', usage: '0 B' },
] as const;

const SHORTCUTS = [
  { keys: 'Cmd + M', action: 'Open Room Heat Map' },
  { keys: 'Cmd + ,', action: 'Open Settings Drawer' },
  { keys: 'Cmd + Q', action: 'Quit Tremor' },
] as const;

export function EngineeringSection() {
  const [expanded, setExpanded] = useState(false);

  return (
    <section id="engineering" className="py-20 sm:py-24">
      <div className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8">
        <motion.div
          initial={{ opacity: 0, y: 18 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, amount: 0.2 }}
          transition={{ type: 'spring', stiffness: 120, damping: 22 }}
          className="max-w-2xl"
        >
          <h2 className="text-3xl font-semibold tracking-[-0.03em] text-slate-50 sm:text-4xl">
            Pure Swift. Zero Electron.
          </h2>
          <p className="mt-3 text-base leading-relaxed text-slate-300">
            Built with AppKit and CoreGraphics as a universal accessory app with no Dock icon.
          </p>
        </motion.div>

        <div className="mt-10 grid grid-cols-1 gap-5 sm:grid-cols-2">
          {METRICS.map((metric, idx) => (
            <motion.div
              key={metric.label}
              initial={{ opacity: 0, y: 16 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true, amount: 0.2 }}
              transition={{ type: 'spring', stiffness: 120, damping: 22, delay: idx * 0.04 }}
              className="rounded-2xl border border-white/10 bg-[#0A111F] p-6 sm:p-7"
            >
              <div className="font-mono text-3xl font-semibold tracking-tight text-emerald-400 tabular-nums sm:text-4xl">
                {metric.value}
              </div>
              <div className="mt-2 text-base font-semibold text-slate-50">{metric.label}</div>
              <p className="mt-2 text-sm leading-relaxed text-slate-400">{metric.detail}</p>
            </motion.div>
          ))}
        </div>

        <div className="mt-6">
          <button
            type="button"
            aria-expanded={expanded}
            aria-controls="cadence-details"
            onClick={() => setExpanded((prev) => !prev)}
            className="inline-flex items-center gap-2 rounded-full border border-white/12 bg-white/[0.03] px-4 py-2 text-sm font-medium text-slate-200 transition-colors hover:border-white/25 hover:text-white active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400"
          >
            <span>Probe cadences and keyboard shortcuts</span>
            <CaretDown
              size={15}
              weight="bold"
              className={`transition-transform duration-200 ${expanded ? 'rotate-180' : ''}`}
            />
          </button>

          <AnimatePresence>
            {expanded && (
              <motion.div
                id="cadence-details"
                initial={{ opacity: 0, height: 0 }}
                animate={{ opacity: 1, height: 'auto' }}
                exit={{ opacity: 0, height: 0 }}
                transition={{ duration: 0.22 }}
                className="overflow-hidden"
              >
                <div className="mt-4 grid grid-cols-1 gap-6 rounded-2xl border border-white/10 bg-[#0A111F] p-6 lg:grid-cols-12">
                  <div className="lg:col-span-8">
                    <h3 className="text-sm font-semibold text-slate-100">Probe Cadences</h3>
                    <div className="mt-3 grid grid-cols-1 gap-3 sm:grid-cols-2">
                      {CADENCES.map((row) => (
                        <div
                          key={row.mode}
                          className="rounded-xl border border-white/[0.07] bg-[#05080F]/70 p-3.5"
                        >
                          <div className="font-mono text-xs font-semibold text-slate-100">
                            {row.mode}
                          </div>
                          <div className="mt-1 text-xs text-slate-400">{row.payload}</div>
                          <div className="mt-1.5 font-mono text-xs text-emerald-400 tabular-nums">
                            {row.usage}
                          </div>
                        </div>
                      ))}
                    </div>
                  </div>

                  <div className="lg:col-span-4">
                    <h3 className="text-sm font-semibold text-slate-100">Keyboard Shortcuts</h3>
                    <div className="mt-3 flex flex-col gap-3">
                      {SHORTCUTS.map((sc) => (
                        <div
                          key={sc.keys}
                          className="flex items-center justify-between rounded-xl border border-white/[0.07] bg-[#05080F]/70 px-3.5 py-2.5"
                        >
                          <span className="text-xs text-slate-300">{sc.action}</span>
                          <kbd className="rounded-md border border-white/15 bg-white/[0.04] px-2 py-0.5 font-mono text-xs text-slate-100">
                            {sc.keys}
                          </kbd>
                        </div>
                      ))}
                    </div>
                  </div>
                </div>
              </motion.div>
            )}
          </AnimatePresence>
        </div>
      </div>
    </section>
  );
}
