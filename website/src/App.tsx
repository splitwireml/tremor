import { MotionConfig } from 'motion/react';
import { Navbar } from './components/Navbar';
import { HeroSection } from './components/HeroSection';
import { VideoShowcase } from './components/VideoShowcase';
import { FeatureBento } from './components/FeatureBento';
import { RoomMapSection } from './components/RoomMapSection';
import { EngineeringSection } from './components/EngineeringSection';
import { InstallSection } from './components/InstallSection';
import { Footer } from './components/Footer';

export function App() {
  return (
    <MotionConfig reducedMotion="user">
      <div className="min-h-screen bg-[#05080F] text-slate-50">
        <a
          href="#main-content"
          className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-[60] focus:rounded-full focus:bg-emerald-500 focus:px-4 focus:py-2 focus:text-sm focus:font-semibold focus:text-[#04120D]"
        >
          Skip to main content
        </a>

        <Navbar />

        <main id="main-content">
          <HeroSection />
          <VideoShowcase />
          <FeatureBento />
          <RoomMapSection />
          <EngineeringSection />
          <InstallSection />
        </main>

        <Footer />
      </div>
    </MotionConfig>
  );
}

export default App;
