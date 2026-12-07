import { useRef, useState } from 'react';
import { useReducedMotion } from 'motion/react';
import { Pause, Play, Volume2, VolumeX } from 'lucide-react';

const TRAILER_SRC = '/assets/trailer/closetmind_trailer.mp4';
const POSTER_SRC = '/assets/trailer/closetmind_trailer_poster.jpg';

export function TrailerShowcase({
  variant = 'desktop',
}: {
  variant?: 'desktop' | 'mobile';
}) {
  const prefersReduced = useReducedMotion();
  const videoRef = useRef<HTMLVideoElement>(null);

  const [videoReady, setVideoReady] = useState(false);
  const [videoError, setVideoError] = useState(false);
  const [playing, setPlaying] = useState(!prefersReduced);
  const [muted, setMuted] = useState(true);
  const [progress, setProgress] = useState(0);

  const handleTogglePlay = () => {
    const vid = videoRef.current;
    if (!vid || videoError) return;
    if (vid.paused) {
      void vid.play();
      setPlaying(true);
    } else {
      vid.pause();
      setPlaying(false);
    }
  };

  const handleToggleMute = () => {
    const vid = videoRef.current;
    if (!vid || videoError) return;
    const next = !muted;
    vid.muted = next;
    setMuted(next);
  };

  const handleTimeUpdate = () => {
    const vid = videoRef.current;
    if (!vid || !Number.isFinite(vid.duration) || vid.duration <= 0) return;
    setProgress(Math.min(100, Math.max(0, (vid.currentTime / vid.duration) * 100)));
  };

  const renderScreenMedia = () => (
    <>
      {!videoError && (
        <video
          ref={videoRef}
          src={TRAILER_SRC}
          poster={POSTER_SRC}
          autoPlay={!prefersReduced}
          muted={muted}
          loop
          playsInline
          preload="auto"
          onLoadedData={() => setVideoReady(true)}
          onTimeUpdate={handleTimeUpdate}
          onError={() => {
            setVideoReady(false);
            setVideoError(true);
          }}
          className="h-[134%] w-full object-cover object-top"
        />
      )}

      {videoError && (
        <img
          src={POSTER_SRC}
          alt="Minh họa hoạt hình 2D ClosetMind biến hóa trang phục trong ứng dụng"
          className="h-full w-full object-cover object-center"
        />
      )}

      {!videoError && (
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-x-0 bottom-0 h-0.5 bg-alabaster/20"
        >
          <div
            className="h-full bg-terra transition-[width] duration-150"
            style={{ width: `${progress}%` }}
          />
        </div>
      )}
    </>
  );

  if (variant === 'mobile') {
    return (
      <div className="mb-6 flex flex-col items-center lg:hidden">
        <div className="relative w-[176px] rounded-[32px] border-[6px] border-espresso bg-espresso p-1 shadow-[0_18px_40px_-18px_rgba(28,25,23,0.3)] sm:w-[192px]">
          <div
            aria-hidden="true"
            className="pointer-events-none absolute left-1/2 top-2.5 z-20 h-2.5 w-14 -translate-x-1/2 rounded-full bg-espresso"
          />
          <div className="relative aspect-[9/16] w-full overflow-hidden rounded-[24px] bg-espresso">
            {renderScreenMedia()}
          </div>
        </div>

        {!videoError && videoReady && (
          <div className="mt-3 flex items-center justify-center gap-2">
            <button
              type="button"
              onClick={handleToggleMute}
              aria-label={muted ? 'Bật tiếng video' : 'Tắt tiếng video'}
              className="inline-flex min-h-[34px] items-center gap-1.5 rounded-full border border-sand bg-surface px-3 text-xs font-medium text-ink transition-colors hover:bg-stone cursor-pointer"
            >
              {muted ? (
                <VolumeX className="h-3.5 w-3.5" aria-hidden="true" />
              ) : (
                <Volume2 className="h-3.5 w-3.5" aria-hidden="true" />
              )}
              <span>{muted ? 'Bật tiếng' : 'Tắt tiếng'}</span>
            </button>

            <button
              type="button"
              onClick={handleTogglePlay}
              aria-label={playing ? 'Tạm dừng video' : 'Phát video'}
              className="inline-flex min-h-[34px] items-center gap-1.5 rounded-full border border-sand bg-surface px-3 text-xs font-medium text-ink transition-colors hover:bg-stone cursor-pointer"
            >
              {playing ? (
                <Pause className="h-3.5 w-3.5" aria-hidden="true" />
              ) : (
                <Play className="h-3.5 w-3.5" aria-hidden="true" />
              )}
              <span>{playing ? 'Tạm dừng' : 'Phát'}</span>
            </button>
          </div>
        )}
      </div>
    );
  }

  return (
    <aside
      aria-label="Giới thiệu ClosetMind"
      className="hidden border-r border-sand bg-stone px-8 py-8 lg:relative lg:flex lg:h-screen lg:flex-col lg:items-center lg:justify-center lg:overflow-hidden xl:px-12"
    >
      {/* Top-left botanical sage branch */}
      <svg
        aria-hidden="true"
        viewBox="0 0 240 220"
        fill="none"
        className="pointer-events-none absolute left-0 top-0 z-0 w-48 select-none animate-branch-sway xl:w-60"
      >
        {/* Main arching stem */}
        <path
          d="M-6 -4 C42 26, 98 62, 174 134"
          stroke="#5C564F"
          strokeOpacity="0.45"
          strokeWidth="2.1"
          strokeLinecap="round"
        />
        {/* Secondary twig */}
        <path
          d="M44 30 C46 72, 34 114, 16 154"
          stroke="#5C564F"
          strokeOpacity="0.38"
          strokeWidth="1.6"
          strokeLinecap="round"
        />
        {/* Upper twig */}
        <path
          d="M84 58 C118 46, 152 38, 188 42"
          stroke="#5C564F"
          strokeOpacity="0.36"
          strokeWidth="1.5"
          strokeLinecap="round"
        />

        {/* Sage leaves along main branch */}
        <path
          d="M36 24 C52 6, 82 6, 92 22 C74 34, 48 34, 36 24 Z"
          fill="#36704D"
          fillOpacity="0.32"
        />
        <path
          d="M39 24 C58 21, 74 21, 88 22"
          stroke="#FAF8F5"
          strokeOpacity="0.45"
          strokeWidth="1"
          strokeLinecap="round"
        />

        <path
          d="M72 48 C64 26, 84 6, 108 12 C104 32, 88 46, 72 48 Z"
          fill="#36704D"
          fillOpacity="0.26"
        />
        <path
          d="M74 45 C84 32, 95 21, 105 14"
          stroke="#FAF8F5"
          strokeOpacity="0.4"
          strokeWidth="0.9"
          strokeLinecap="round"
        />

        <path
          d="M114 82 C134 62, 164 60, 176 78 C156 92, 130 92, 114 82 Z"
          fill="#36704D"
          fillOpacity="0.38"
        />
        <path
          d="M118 82 C138 78, 155 77, 171 78"
          stroke="#FAF8F5"
          strokeOpacity="0.45"
          strokeWidth="1"
          strokeLinecap="round"
        />

        <path
          d="M118 88 C98 106, 96 134, 114 148 C128 130, 130 106, 118 88 Z"
          fill="#36704D"
          fillOpacity="0.28"
        />
        <path
          d="M118 92 C117 110, 116 128, 114 143"
          stroke="#FAF8F5"
          strokeOpacity="0.4"
          strokeWidth="0.9"
          strokeLinecap="round"
        />

        <path
          d="M158 118 C176 106, 202 114, 208 134 C188 142, 168 134, 158 118 Z"
          fill="#36704D"
          fillOpacity="0.42"
        />
        <path
          d="M161 120 C178 124, 192 128, 204 132"
          stroke="#FAF8F5"
          strokeOpacity="0.45"
          strokeWidth="0.9"
          strokeLinecap="round"
        />

        {/* Leaves along secondary twig */}
        <path
          d="M38 76 C14 70, 2 88, 12 106 C30 100, 40 88, 38 76 Z"
          fill="#36704D"
          fillOpacity="0.34"
        />
        <path
          d="M28 118 C46 116, 62 130, 56 148 C40 144, 28 132, 28 118 Z"
          fill="#36704D"
          fillOpacity="0.26"
        />
        <path
          d="M148 40 C162 24, 186 24, 196 38 C180 48, 160 48, 148 40 Z"
          fill="#36704D"
          fillOpacity="0.3"
        />

        {/* Subtle warm terracotta buds */}
        <circle cx="96" cy="54" r="3.2" fill="#C67D4B" fillOpacity="0.55" />
        <circle cx="42" cy="96" r="2.6" fill="#C67D4B" fillOpacity="0.5" />
        <circle cx="144" cy="108" r="2.8" fill="#C67D4B" fillOpacity="0.52" />
      </svg>

      {/* Bottom-right flowing terracotta ribbon & drifting sage leaves */}
      <svg
        aria-hidden="true"
        viewBox="0 0 260 220"
        fill="none"
        className="pointer-events-none absolute bottom-0 right-0 z-0 w-52 select-none animate-float-slow xl:w-64"
      >
        {/* Tapered flowing terracotta ribbon */}
        <path
          d="M266 218 C218 192, 224 148, 174 144 C136 141, 126 168, 96 154"
          stroke="#C67D4B"
          strokeOpacity="0.46"
          strokeWidth="8"
          strokeLinecap="round"
        />
        <path
          d="M266 218 C218 192, 224 148, 174 144 C136 141, 126 168, 96 154"
          stroke="#FAF8F5"
          strokeOpacity="0.35"
          strokeWidth="1.4"
          strokeLinecap="round"
        />
        <path
          d="M254 226 C214 210, 194 184, 154 190"
          stroke="#C67D4B"
          strokeOpacity="0.28"
          strokeWidth="3.5"
          strokeLinecap="round"
        />

        {/* 3 drifting sage leaves */}
        <path
          d="M138 112 C152 98, 174 102, 176 118 C160 124, 144 120, 138 112 Z"
          fill="#36704D"
          fillOpacity="0.38"
        />
        <path
          d="M196 118 C208 100, 232 100, 238 116 C222 126, 206 126, 196 118 Z"
          fill="#36704D"
          fillOpacity="0.32"
        />
        <path
          d="M174 174 C188 164, 208 172, 210 188 C194 192, 180 186, 174 174 Z"
          fill="#36704D"
          fillOpacity="0.42"
        />

        {/* 3 crisp 4-point editorial star sparkles */}
        <path
          d="M116 126 L118 132 L124 134 L118 136 L116 142 L114 136 L108 134 L114 132 Z"
          fill="#C67D4B"
          fillOpacity="0.65"
        />
        <path
          d="M218 82 L219.8 87 L225 88.8 L219.8 90.6 L218 96 L216.2 90.6 L211 88.8 L216.2 87 Z"
          fill="#C67D4B"
          fillOpacity="0.58"
        />
        <path
          d="M148 166 L149.4 170 L153.4 171.4 L149.4 172.8 L148 176.8 L146.6 172.8 L142.6 171.4 L146.6 170 Z"
          fill="#C67D4B"
          fillOpacity="0.55"
        />
      </svg>

      {/* Compact Smartphone Mockup (9:16) */}
      <div className="relative z-10 w-[264px] rounded-[42px] border-[8px] border-espresso bg-espresso p-1.5 shadow-[0_28px_64px_-24px_rgba(28,25,23,0.32)] xl:w-[288px]">
        <div
          aria-hidden="true"
          className="pointer-events-none absolute left-1/2 top-3.5 z-20 h-3.5 w-20 -translate-x-1/2 rounded-full bg-espresso"
        />
        <div className="relative aspect-[9/16] w-full overflow-hidden rounded-[32px] bg-espresso">
          {renderScreenMedia()}
        </div>
      </div>

      {/* Editorial Quote & Minimal Controls Below Phone */}
      <div className="relative z-10 mt-5 max-w-sm text-center">
        <p className="m-0 font-serif text-xl leading-snug text-ink xl:text-2xl">
          Mỗi bộ đồ đẹp đều bắt đầu từ một tủ đồ được sắp gọn.
        </p>
        <p className="m-0 mt-1.5 text-xs text-umber xl:text-sm">
          Phối đồ theo thời tiết, thử đồ AI và đồng bộ trên mọi thiết bị.
        </p>

        {!videoError && videoReady && (
          <div className="mt-4 flex items-center justify-center gap-2">
            <button
              type="button"
              onClick={handleToggleMute}
              aria-label={muted ? 'Bật tiếng video' : 'Tắt tiếng video'}
              className="inline-flex min-h-[36px] items-center gap-1.5 rounded-full border border-sand bg-surface px-3.5 text-xs font-medium text-ink transition-colors hover:bg-alabaster cursor-pointer"
            >
              {muted ? (
                <VolumeX className="h-3.5 w-3.5" aria-hidden="true" />
              ) : (
                <Volume2 className="h-3.5 w-3.5" aria-hidden="true" />
              )}
              <span>{muted ? 'Bật tiếng' : 'Tắt tiếng'}</span>
            </button>

            <button
              type="button"
              onClick={handleTogglePlay}
              aria-label={playing ? 'Tạm dừng video' : 'Phát video'}
              className="inline-flex min-h-[36px] items-center gap-1.5 rounded-full border border-sand bg-surface px-3.5 text-xs font-medium text-ink transition-colors hover:bg-alabaster cursor-pointer"
            >
              {playing ? (
                <Pause className="h-3.5 w-3.5" aria-hidden="true" />
              ) : (
                <Play className="h-3.5 w-3.5" aria-hidden="true" />
              )}
              <span>{playing ? 'Tạm dừng' : 'Phát'}</span>
            </button>
          </div>
        )}
      </div>
    </aside>
  );
}
