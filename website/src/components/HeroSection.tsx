import { useState } from 'react';
import { AnimatePresence, motion } from 'motion/react';
import { DownloadSimple, Play, Pulse, Warning, Siren } from '@phosphor-icons/react';
import { mediaUrl } from '../lib/media';
import { useDownloadUrl } from '../lib/useDownloadUrl';

type TelemetryState = 'stable' | 'tremor' | 'drop';

interface StateConfig {
  id: TelemetryState;
  label: string;
  rtt: string;
  menubarSrc: string;
  popoverSrc: string;
  popoverAlt: string;
  showHud: boolean;
  accentClass: string;
  glowClass: string;
}

const STATES: Record<TelemetryState, StateConfig> = {
  stable: {
    id: 'stable',
    label: 'Stable',
    rtt: '18 ms',
    menubarSrc: mediaUrl('shots/menubar_stable.png'),
    popoverSrc: mediaUrl('shots/popover_stable.png'),
    popoverAlt: 'Tremor macOS popover in stable state showing 18 ms latency and 0 percent drop risk',
    showHud: false,
    accentClass: 'text-emerald-400',
    glowClass: 'bg-emerald-500/14',
  },
  tremor: {
    id: 'tremor',
    label: 'Tremor',
    rtt: '136 ms',
    menubarSrc: mediaUrl('shots/menubar_drop.png'),
    popoverSrc: mediaUrl('shots/popover_tremor.png'),
    popoverAlt: 'Tremor macOS popover in tremor warning state showing 136 ms rising latency and 49 percent drop risk',
    showHud: false,
    accentClass: 'text-amber-400',
    glowClass: 'bg-amber-500/14',
  },
  drop: {
    id: 'drop',
    label: 'Drop Imminent',
    rtt: '250 ms',
    menubarSrc: mediaUrl('shots/menubar_drop.png'),
    popoverSrc: mediaUrl('shots/popover_drop.png'),
    popoverAlt: 'Tremor macOS popover in drop imminent state showing 250 ms latency spike and 74 percent drop risk',
    showHud: true,
    accentClass: 'text-rose-400',
    glowClass: 'bg-rose-500/16',
  },
};

const STATE_ORDER: TelemetryState[] = ['stable', 'tremor', 'drop'];

function StateIcon({ id }: { id: TelemetryState }) {
  if (id === 'stable') return <Pulse size={15} weight="bold" />;
  if (id === 'tremor') return <Warning size={15} weight="bold" />;
  return <Siren size={15} weight="bold" />;
}

export function HeroSection() {
  const [activeState, setActiveState] = useState<TelemetryState>('stable');
  const current = STATES[activeState];

  return (
    <section
      id="top"
      className="relative min-h-[100dvh] pt-24 pb-14 flex items-center overflow-hidden"
    >
      <div className="seismo-grid pointer-events-none absolute inset-0" aria-hidden="true" />
      <div
        className="pointer-events-none absolute -top-32 left-1/2 h-[540px] w-[780px] -translate-x-1/2 rounded-full bg-emerald-500/[0.07] blur-[110px]"
        aria-hidden="true"
      />

      <div className="relative mx-auto w-full max-w-7xl px-4 sm:px-6 lg:px-8">
        <div className="grid grid-cols-1 items-center gap-12 lg:grid-cols-12 lg:gap-10">
          <div className="lg:col-span-6">
            <p className="font-mono text-[11px] font-medium uppercase tracking-[0.18em] text-emerald-400">
              MACOS MENU BAR MONITOR
            </p>

            <h1 className="mt-4 text-4xl font-semibold tracking-[-0.035em] leading-[1.05] text-slate-50 sm:text-5xl lg:text-[3.5rem]">
              Know before your Wi-Fi drops.
            </h1>

            <p className="mt-5 max-w-[48ch] text-base leading-relaxed text-slate-300 sm:text-lg">
              A native macOS menu bar seismograph that warns you before connections freeze, tracks hotspot data, and maps home Wi-Fi.
            </p>

            <div className="mt-8 flex flex-wrap items-center gap-3.5">
              <DownloadButton />

              <a
                href="#install"
                className="inline-flex items-center justify-center rounded-full border border-white/15 bg-white/[0.03] px-6 py-3 text-sm font-medium text-slate-100 transition-all hover:border-white/30 hover:bg-white/[0.06] active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400 whitespace-nowrap"
              >
                Other ways to install
              </a>

              <a
                href="#demo"
                className="inline-flex items-center justify-center gap-2 rounded-full border border-white/15 bg-white/[0.03] px-6 py-3 text-sm font-medium text-slate-100 transition-all hover:border-white/30 hover:bg-white/[0.06] active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400 whitespace-nowrap"
              >
                <Play size={15} weight="fill" className="text-emerald-400" />
                Watch 30s Demo
              </a>
            </div>
          </div>

          <motion.div
            initial={false}
            animate={{ opacity: 1, y: 0 }}
            className="lg:col-span-6 flex w-full flex-col items-center"
          >
            <div className="relative w-full max-w-[440px] rounded-2xl border border-white/10 bg-[#0A111F]/90 p-5 sm:p-6 shadow-2xl">
              <div
                className={`pointer-events-none absolute inset-6 rounded-full blur-[72px] transition-colors duration-500 ${current.glowClass}`}
                aria-hidden="true"
              />

              <div className="relative flex items-center justify-end pb-3">
                <AnimatePresence mode="wait">
                  <motion.img
                    key={current.menubarSrc}
                    src={current.menubarSrc}
                    alt={`macOS menu bar item in ${current.label} state`}
                    initial={{ opacity: 0, y: -4 }}
                    animate={{ opacity: 1, y: 0 }}
                    exit={{ opacity: 0, y: 4 }}
                    transition={{ duration: 0.18 }}
                    className="h-9 w-auto rounded-lg border border-white/10 shadow-lg"
                  />
                </AnimatePresence>
              </div>

              <div className="relative h-[440px] sm:h-[470px] flex flex-col items-center justify-start">
                <AnimatePresence>
                  {current.showHud && (
                    <motion.div
                      initial={{ opacity: 0, y: -10, scale: 0.97 }}
                      animate={{ opacity: 1, y: 0, scale: 1 }}
                      exit={{ opacity: 0, y: -8, scale: 0.97 }}
                      transition={{ type: 'spring', stiffness: 220, damping: 24 }}
                      className="mb-3 w-full max-w-[330px]"
                    >
                      <img
                        src={mediaUrl('shots/hud_drop.png')}
                        alt="Tremor floating HUD warning banner: Heads up, signal fading"
                        className="w-full h-auto rounded-xl border border-rose-500/30 shadow-xl"
                      />
                    </motion.div>
                  )}
                </AnimatePresence>

                <AnimatePresence mode="wait">
                  <motion.img
                    key={current.id}
                    src={current.popoverSrc}
                    alt={current.popoverAlt}
                    initial={{ opacity: 0, y: 8 }}
                    animate={{ opacity: 1, y: 0 }}
                    exit={{ opacity: 0, y: -6 }}
                    transition={{ duration: 0.2 }}
                    className={`${
                      current.showHud ? 'max-h-[365px] sm:max-h-[395px]' : 'max-h-[430px] sm:max-h-[465px]'
                    } w-auto rounded-2xl border border-white/12 shadow-[0_24px_60px_rgba(0,0,0,0.65)] transition-[max-height] duration-300`}
                  />
                </AnimatePresence>
              </div>
            </div>

            <div
              role="tablist"
              aria-label="Preview connection states"
              className="mt-4 inline-flex max-w-full flex-wrap justify-center items-center gap-1 rounded-full border border-white/10 bg-[#0A111F] p-1"
            >
              {STATE_ORDER.map((id) => {
                const state = STATES[id];
                const selected = activeState === id;
                return (
                  <button
                    key={id}
                    role="tab"
                    type="button"
                    aria-selected={selected}
                    onClick={() => setActiveState(id)}
                    className={`inline-flex items-center gap-1.5 rounded-full px-2.5 py-1.5 text-xs font-medium transition-all active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400 whitespace-nowrap sm:px-3.5 ${
                      selected
                        ? 'bg-white/10 text-slate-50 shadow-sm'
                        : 'text-slate-400 hover:text-slate-200'
                    }`}
                  >
                    <span className={selected ? state.accentClass : 'text-slate-400'}>
                      <StateIcon id={id} />
                    </span>
                    <span>{state.label}</span>
                    <span className="hidden font-mono text-[11px] tabular-nums text-slate-400 sm:inline">
                      {state.rtt}
                    </span>
                  </button>
                );
              })}
            </div>
          </motion.div>
        </div>
      </div>
    </section>
  );
}

function DownloadButton() {
  const download = useDownloadUrl();
  return (
    <a
      href={download.url}
      className="inline-flex items-center justify-center gap-2 rounded-full bg-emerald-500 px-6 py-3 text-sm font-semibold text-[#04120D] transition-all hover:bg-emerald-400 active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-300 whitespace-nowrap"
    >
      <DownloadSimple size={16} weight="bold" />
      Download for Mac
    </a>
  );
}
