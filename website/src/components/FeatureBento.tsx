import { motion } from 'motion/react';
import { Gauge, WifiHigh, BellSimple } from '@phosphor-icons/react';
import { mediaUrl } from '../lib/media';

export function FeatureBento() {
  return (
    <section id="features" className="py-20 sm:py-24">
      <div className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8">
        <motion.div
          initial={{ opacity: 0, y: 18 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, amount: 0.2 }}
          transition={{ type: 'spring', stiffness: 120, damping: 22 }}
          className="max-w-2xl"
        >
          <h2 className="text-3xl font-semibold tracking-[-0.03em] text-slate-50 sm:text-4xl">
            Built for video calls, commutes, and hotspots.
          </h2>
          <p className="mt-3 text-base leading-relaxed text-slate-300">
            Quiet in your menu bar until latency climbs, packets stall, or you want a quick check.
          </p>
        </motion.div>

        <div className="mt-10 grid grid-cols-1 gap-5 md:grid-cols-12">
          <motion.article
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, amount: 0.15 }}
            transition={{ type: 'spring', stiffness: 120, damping: 22 }}
            className="md:col-span-7 flex flex-col justify-between overflow-hidden rounded-2xl border border-white/10 bg-gradient-to-br from-[#0F172A] via-[#0A111F] to-[#081512] p-6 sm:p-8"
          >
            <div>
              <h3 className="text-xl font-semibold tracking-tight text-slate-50">
                Early Drop Prediction
              </h3>
              <p className="mt-2.5 max-w-[52ch] text-sm leading-relaxed text-slate-300">
                A 120-sample RingBuffer compares live RTT against your rolling baseline, tracking latency slope, RFC 3550 jitter, and packet loss so alerts fire before Zoom, Meet, or Teams freezes.
              </p>
            </div>

            <div className="mt-8 rounded-xl border border-white/10 bg-[#05080F]/80 p-4 sm:p-5">
              <img
                src={mediaUrl('shots/hud_drop.png')}
                alt="Tremor HUD alert reading Heads up, signal fading, RTT plus 232 ms above baseline"
                className="mx-auto w-full max-w-[400px] h-auto rounded-lg shadow-lg"
              />
            </div>
          </motion.article>

          <motion.article
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, amount: 0.15 }}
            transition={{ type: 'spring', stiffness: 120, damping: 22, delay: 0.05 }}
            className="md:col-span-5 flex flex-col justify-between overflow-hidden rounded-2xl border border-white/10 bg-[#0A111F] px-6 pt-6 sm:px-8 sm:pt-8"
          >
            <div>
              <h3 className="text-xl font-semibold tracking-tight text-slate-50">
                One-Click Speed Test
              </h3>
              <p className="mt-2.5 text-sm leading-relaxed text-slate-300">
                Run an on-demand 8-second multi-stream download and upload check directly from the menu bar, excluding the initial 0.6s TCP warmup ramp for steady-state Mbps.
              </p>
            </div>

            <div className="mt-6 -mb-1 flex justify-center overflow-hidden">
              <img
                src={mediaUrl('shots/popover_speed.png')}
                alt="Tremor speed test readout showing 412 Mbps download and 187 Mbps upload"
                className="h-[270px] w-auto object-cover object-bottom rounded-t-xl border border-b-0 border-white/12 shadow-2xl"
              />
            </div>
          </motion.article>

          <motion.article
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, amount: 0.15 }}
            transition={{ type: 'spring', stiffness: 120, damping: 22, delay: 0.08 }}
            className="md:col-span-4 rounded-2xl border border-emerald-500/20 bg-gradient-to-b from-emerald-500/[0.08] to-[#0A111F] p-6 sm:p-7"
          >
            <div className="inline-flex h-10 w-10 items-center justify-center rounded-xl border border-emerald-500/25 bg-emerald-500/10 text-emerald-400">
              <Gauge size={20} weight="duotone" />
            </div>
            <h3 className="mt-5 text-lg font-semibold tracking-tight text-slate-50">
              Hotspot &amp; Data Session
            </h3>
            <p className="mt-2 text-sm leading-relaxed text-slate-300">
              Reads physical interface counters via Darwin getifaddrs, separating This Mac traffic from Tremor only bytes with a pauseable session stopwatch.
            </p>
          </motion.article>

          <motion.article
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, amount: 0.15 }}
            transition={{ type: 'spring', stiffness: 120, damping: 22, delay: 0.12 }}
            className="relative overflow-hidden md:col-span-4 rounded-2xl border border-white/10 bg-[#0A111F] p-6 sm:p-7"
          >
            <div className="seismo-grid pointer-events-none absolute inset-0 opacity-70" aria-hidden="true" />
            <div className="relative">
              <div className="inline-flex h-10 w-10 items-center justify-center rounded-xl border border-white/15 bg-white/[0.04] text-emerald-400">
                <WifiHigh size={20} weight="duotone" />
              </div>
              <h3 className="mt-5 text-lg font-semibold tracking-tight text-slate-50">
                288 KB/hr Footprint
              </h3>
              <p className="mt-2 text-sm leading-relaxed text-slate-300">
                Sends minimal 20-byte ICMP echo probes with automatic TCP-443 fallback on strict Wi-Fi, dropping to 0 B when your Mac sleeps or goes offline.
              </p>
            </div>
          </motion.article>

          <motion.article
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, amount: 0.15 }}
            transition={{ type: 'spring', stiffness: 120, damping: 22, delay: 0.16 }}
            className="md:col-span-4 rounded-2xl border border-white/10 bg-[#0F172A] p-6 sm:p-7"
          >
            <div className="inline-flex h-10 w-10 items-center justify-center rounded-xl border border-white/15 bg-white/[0.04] text-emerald-400">
              <BellSimple size={20} weight="duotone" />
            </div>
            <h3 className="mt-5 text-lg font-semibold tracking-tight text-slate-50">
              Single-Channel Calm Alerts
            </h3>
            <p className="mt-2 text-sm leading-relaxed text-slate-300">
              Choose the frosted Tremor HUD, native macOS Banners, or Silent mode. Cooldown gating prevents alert floods during sustained outages.
            </p>
          </motion.article>
        </div>
      </div>
    </section>
  );
}
