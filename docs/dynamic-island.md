# Dynamic Island visual regression check

In the compact, minimal and expanded previews in `RestTimerLiveActivity.swift`,
compare the 145 BPM samples with and without a rest. Also check a sample
without a reading. No heart or placeholder number should appear in that case.

On a device, start a workout with heart rate tracking, log a set to start
a rest, and leave PowerJack. Start another Live Activity or media playback.
Check both launch orders and end the second activity. iOS chooses which app
is attached to the camera and how much space each app gets.

With a live reading, check that the heart and all three digits stay visible
in each presentation, including when PowerJack is the detached dot.

- Full compact — countdown and set on the left, exercise and heart rate on
  the right. The countdown fits on one line. Outside rest the digits grow
  and the BPM suffix disappears.
- Reduced-width compact — during rest the orange countdown sits beside
  the smaller heart rate. After rest the badge returns and the digits grow.
  iOS may place both regions on the same side of the camera.
- Minimal — the orange ring shows progress during rest. Check the bottom
  corners of the 1 and 5 for overlap with the ring. When rest ends the
  digits grow to use the available space.
- Expanded — long-press the Island. The heart rate fits beside the set
  even with a long exercise name and an active countdown.
