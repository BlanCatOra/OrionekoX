package org.telegram.ox.ui.home;

/** Integrates an edge drag in pixels per second, retaining subpixel travel between frames. */
final class OxDragAutoScroll {
    private long lastMillis;
    private float remainder;

    void reset(long nowMillis) {
        lastMillis = nowMillis;
        remainder = 0;
    }

    int step(float pointer, float top, float bottom, float edge, float speed, long nowMillis) {
        long elapsed = Math.min(50, Math.max(0, nowMillis - lastMillis));
        lastMillis = Math.max(lastMillis, nowMillis);
        float direction = 0;
        if (edge > 0 && bottom > top && speed > 0) {
            float zone = Math.min(edge, (bottom - top) / 2);
            if (pointer < top + zone) direction = -Math.min(1, (top + zone - pointer) / zone);
            else if (pointer > bottom - zone) direction = Math.min(1, (pointer - bottom + zone) / zone);
        }
        if (direction == 0) { remainder = 0; return 0; }
        if (remainder * direction < 0) remainder = 0;
        float travel = direction * speed * elapsed / 1000f + remainder;
        int pixels = (int) travel;
        remainder = travel - pixels;
        return pixels;
    }

    void reachedBoundary() { remainder = 0; }
}
