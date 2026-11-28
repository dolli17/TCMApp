import { stundenText } from "@tcm/core";

/** Der Stand des Arbeitsdienstes als Balken, wie ProgressView in iOS: blue auf surf-3. */
export function DienstBalken({ ist, soll }: { ist: number; soll: number }) {
  return (
    <span
      className="dienst-fortschritt"
      role="img"
      aria-label={`${stundenText(ist)} von ${stundenText(soll)} Stunden geleistet`}
    >
      <i style={{ width: `${Math.min(100, (ist / soll) * 100)}%` }} />
    </span>
  );
}
