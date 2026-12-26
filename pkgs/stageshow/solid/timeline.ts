import { createSignal, onCleanup, onMount } from "solid-js";

type Beat = readonly [holdMs: number, next: string];

// The final beat doubles as the server-rendered and reduced-motion poster.
export function createTimeline(
  target: () => HTMLElement,
  initial: string,
  beats: readonly [Beat, ...Beat[]],
) {
  const poster = beats[beats.length - 1]![1];
  const [phase, setPhase] = createSignal(poster);

  onMount(() => {
    const motion = window.matchMedia("(prefers-reduced-motion: reduce)");
    if (motion.matches) return;

    let timer: number | undefined;
    let index = 0;
    let stopped = false;
    function advance() {
      const beat = beats[index++];
      if (!beat) return;
      timer = window.setTimeout(() => {
        setPhase(beat[1]);
        advance();
      }, beat[0]);
    }

    setPhase(initial);
    const observer = new IntersectionObserver(entries => {
      if (stopped || index || !entries.some(entry => entry.isIntersecting)) return;
      observer.disconnect();
      advance();
    });
    observer.observe(target());

    function stop() {
      stopped = true;
      observer.disconnect();
      window.clearTimeout(timer);
      motion.removeEventListener("change", showPoster);
    }
    function showPoster() {
      stop();
      setPhase(poster);
    }
    motion.addEventListener("change", showPoster);
    onCleanup(stop);
  });

  return phase;
}
