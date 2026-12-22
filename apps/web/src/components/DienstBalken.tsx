import { stundenText } from "@tcm/core";

/** Der Stand des Arbeitsdienstes als Balken, wie ProgressView in iOS: blue auf surf-3. */
export function DienstBalken({ ist, soll }: { ist: number; soll: number }) {
  return (
    <span
      className="dienst-fortschritt"
      role="progressbar"
      aria-label="Bestätigte Arbeitsstunden"
      aria-valuenow={Math.min(ist, soll)}
      aria-valuemin={0}
      aria-valuemax={soll}
      aria-valuetext={`${stundenText(ist)} von ${stundenText(soll)} Stunden bestätigt`}
    >
      <i style={{ width: `${Math.min(100, (ist / soll) * 100)}%` }} />
    </span>
  );
}
