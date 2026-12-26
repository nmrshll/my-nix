import { createTimeline } from "./timeline";
import "./save-demo.css";

export function SaveDemo() {
  let scene!: HTMLDivElement;
  const phase = createTimeline(() => scene, "ready", [
    [500, "aim"],
    [650, "press"],
    [150, "saved"],
  ]);

  return (
    <div ref={scene} class="save-demo" data-phase={phase()}
      role="img" aria-label="Saving the weekly report adds it to your library">
      <span>Weekly report</span>
      <span class="save-demo-action" data-target="save">
        {phase() === "saved" ? "Saved" : "Save"}
        <svg aria-hidden="true" viewBox="0 0 20 24" width="20" height="24">
          <path d="M2 2 17 14 10 14 7 21Z" fill="#17181a" stroke="white" stroke-width="1.5" />
        </svg>
      </span>
    </div>
  );
}
