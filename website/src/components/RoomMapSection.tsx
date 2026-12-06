import { useState } from 'react';
import { AnimatePresence, motion } from 'motion/react';
import { mediaUrl } from '../lib/media';

type MapView = 'rooms' | 'floor';

const VIEWS: Record<MapView, { label: string; src: string; alt: string }> = {
  rooms: {
    label: 'Rooms View',
    src: mediaUrl('shots/heatmap_rooms.png'),
    alt: 'Tremor Room Heat Map in Rooms View showing Office A+, Living Room A, Kitchen B+, and Bedroom B- with an overall A- Wi-Fi score',
  },
  floor: {
    label: 'Floor Map',
    src: mediaUrl('shots/heatmap_floor.png'),
    alt: 'Tremor Room Heat Map in Floor Map spatial view showing draggable pins across rooms and weighted 14-day score breakdown',
  },
};

const HIGHLIGHTS = [
  {
    title: 'Opt-In Per SSID',
    body: 'Mobile hotspots and travel networks stay unchecked by default so they never skew your home baseline.',
  },
  {
    title: 'Mesh Pod Roaming',
    body: 'Recognizes unique BSSID access points and switches active rooms automatically as you walk around.',
  },
  {
    title: 'Evolving Wi-Fi Score',
    body: 'Weights Coverage, Stability, Signal, and Speed/RTT into an A+ to F rating as confidence matures.',
  },
  {
    title: '14-Day Local Baselines',
    body: 'Stored locally in Application Support with alerts when a room drops sharply below its 14-day median.',
  },
] as const;

export function RoomMapSection() {
  const [view, setView] = useState<MapView>('rooms');
  const active = VIEWS[view];

  return (
    <section id="room-map" className="py-20 sm:py-24">
      <div className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8">
        <motion.div
          initial={{ opacity: 0, y: 18 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, amount: 0.2 }}
          transition={{ type: 'spring', stiffness: 120, damping: 22 }}
          className="max-w-2xl"
        >
          <h2 className="text-3xl font-semibold tracking-[-0.03em] text-slate-50 sm:text-4xl">
            Map every room. Find dead zones over 14 days.
          </h2>
          <p className="mt-3 text-base leading-relaxed text-slate-300">
            Opt in per home Wi-Fi network to score rooms, follow mesh nodes automatically, and spot regressions.
          </p>
        </motion.div>

        <div className="mt-8 flex items-center justify-between gap-4">
          <div
            role="tablist"
            aria-label="Room Map display modes"
            className="inline-flex items-center gap-1 rounded-full border border-white/10 bg-[#0A111F] p-1"
          >
            {(['rooms', 'floor'] as const).map((key) => {
              const selected = view === key;
              return (
                <button
                  key={key}
                  role="tab"
                  type="button"
                  aria-selected={selected}
                  onClick={() => setView(key)}
                  className={`rounded-full px-4 py-1.5 text-xs font-medium transition-all active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400 whitespace-nowrap ${
                    selected
                      ? 'bg-emerald-500 text-[#04120D] font-semibold'
                      : 'text-slate-300 hover:text-white'
                  }`}
                >
                  {VIEWS[key].label}
                </button>
              );
            })}
          </div>
        </div>

        <motion.div
          initial={{ opacity: 0, y: 18 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, amount: 0.15 }}
          transition={{ type: 'spring', stiffness: 110, damping: 22 }}
          className="mt-5 overflow-hidden rounded-2xl border border-white/10 bg-[#0A111F] p-3 sm:p-5 shadow-2xl"
        >
          <div className="mx-auto max-w-4xl">
            <AnimatePresence mode="wait">
              <motion.img
                key={view}
                src={active.src}
                alt={active.alt}
                initial={{ opacity: 0, y: 6 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0, y: -6 }}
                transition={{ duration: 0.2 }}
                className="w-full h-auto rounded-xl border border-white/10 shadow-xl"
              />
            </AnimatePresence>
          </div>
        </motion.div>

        <div className="mt-10 grid grid-cols-1 gap-7 border-t border-white/10 pt-8 sm:grid-cols-2 lg:grid-cols-4">
          {HIGHLIGHTS.map((item) => (
            <div key={item.title}>
              <h3 className="text-sm font-semibold text-slate-50">{item.title}</h3>
              <p className="mt-1.5 text-sm leading-relaxed text-slate-400">{item.body}</p>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}
