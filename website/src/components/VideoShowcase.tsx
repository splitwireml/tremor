import { useState } from 'react';
import { motion } from 'motion/react';
import { Play, ArrowSquareOut } from '@phosphor-icons/react';
import { LINKS, mediaUrl } from '../lib/media';

export function VideoShowcase() {
  const [playing, setPlaying] = useState(false);
  const [videoError, setVideoError] = useState(false);

  return (
    <section id="demo" className="py-20 sm:py-24">
      <div className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8">
        <motion.div
          initial={{ opacity: 0, y: 18 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, amount: 0.2 }}
          transition={{ type: 'spring', stiffness: 120, damping: 22 }}
          className="max-w-2xl"
        >
          <h2 className="text-3xl font-semibold tracking-[-0.03em] text-slate-50 sm:text-4xl">
            Thirty seconds before a blackout.
          </h2>
          <p className="mt-3 text-base leading-relaxed text-slate-300">
            Real macOS captures showing live drop prediction, speed checks, and room heat mapping.
          </p>
        </motion.div>

        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, amount: 0.15 }}
          transition={{ type: 'spring', stiffness: 110, damping: 22, delay: 0.05 }}
          className="mt-10 overflow-hidden rounded-2xl border border-white/10 bg-[#0A111F] shadow-2xl"
        >
          <div className="relative aspect-video w-full bg-[#05080F]">
            {!playing ? (
              <div className="relative h-full w-full">
                <img
                  src={mediaUrl('video-poster.jpg')}
                  alt="Tremor for macOS 30-second explainer video preview"
                  className="h-full w-full object-cover"
                />
                <div
                  className="absolute inset-0 bg-gradient-to-t from-[#05080F]/60 via-transparent to-transparent"
                  aria-hidden="true"
                />
                <button
                  type="button"
                  onClick={() => setPlaying(true)}
                  aria-label="Play 30-second Tremor explainer video"
                  className="group absolute left-1/2 top-1/2 inline-flex -translate-x-1/2 -translate-y-1/2 items-center gap-3 rounded-full bg-emerald-500 px-6 py-3.5 text-sm font-semibold text-[#04120D] shadow-[0_16px_48px_rgba(16,185,129,0.35)] transition-all hover:bg-emerald-400 hover:scale-[1.03] active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-300 whitespace-nowrap"
                >
                  <Play size={18} weight="fill" />
                  <span>Play Explainer</span>
                  <span className="font-mono text-xs tabular-nums opacity-80">0:30</span>
                </button>
              </div>
            ) : videoError ? (
              <div className="flex h-full w-full flex-col items-center justify-center gap-4 p-6 text-center">
                <p className="text-sm text-slate-300">
                  Unable to play the embedded video in this browser.
                </p>
                <a
                  href={LINKS.rawVideo}
                  target="_blank"
                  rel="noreferrer"
                  className="inline-flex items-center gap-2 rounded-full bg-emerald-500 px-5 py-2.5 text-sm font-semibold text-[#04120D] transition-colors hover:bg-emerald-400 whitespace-nowrap"
                >
                  Open MP4 on GitHub
                  <ArrowSquareOut size={16} weight="bold" />
                </a>
              </div>
            ) : (
              <video
                src={mediaUrl('tremor-explainer-30s.mp4')}
                poster={mediaUrl('video-poster.jpg')}
                controls
                autoPlay
                playsInline
                onError={() => setVideoError(true)}
                className="h-full w-full bg-black object-contain"
              />
            )}
          </div>
        </motion.div>
      </div>
    </section>
  );
}
