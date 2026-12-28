// Classify the completed swipe once, using displacement instead of board position.
export function swipeAction(dx, dy) {
  const across = Math.abs(dx);
  if (dy >= 22 && dy >= across * 0.9) return 'drop';
  if (across >= 18 && across > Math.abs(dy)) return dx < 0 ? 'left' : 'right';
  return null;
}
