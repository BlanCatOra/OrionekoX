package io.github.blancatora.orionekox.runtime.display;

import android.os.Bundle;
import android.view.Surface;
import io.github.blancatora.orionekox.runtime.display.IOxSecondaryDisplayGestureObserver;
import io.github.blancatora.orionekox.runtime.display.IOxSecondaryDisplayTextGuard;

interface IOxSecondaryDisplayService {
    Bundle attach(IBinder clientLifetime) = 1;
    Bundle start(String sessionId, String component, int width, int height, int density, in Surface surface) = 2;
    Bundle inspectForeground(String sessionId) = 3;
    Bundle setOwner(String sessionId, @nullable String agentId, long controlEpoch, boolean allowAppSwitch) = 4;
    Bundle touch(String sessionId, @nullable String agentId, long controlEpoch, long foregroundEpoch, long inputSequence,
        float x, float y, float toX, float toY, boolean swipe, @nullable IOxSecondaryDisplayGestureObserver observer) = 5;
    Bundle pressBack(String sessionId, @nullable String agentId, long controlEpoch, long foregroundEpoch, long inputSequence) = 6;
    void stop(String sessionId) = 7;
    Bundle typeText(String sessionId, @nullable String agentId, long controlEpoch, long foregroundEpoch, long inputSequence,
        String text, IOxSecondaryDisplayTextGuard guard) = 8;
    Bundle longPress(String sessionId, @nullable String agentId, long controlEpoch, long foregroundEpoch, long inputSequence,
        float x, float y, int timeoutMs, @nullable IOxSecondaryDisplayGestureObserver observer) = 9;
    Bundle pressKey(String sessionId, @nullable String agentId, long controlEpoch, long foregroundEpoch, long inputSequence, String key) = 10;
    Bundle rotate(String sessionId, long controlEpoch, in Surface surface) = 11;
    Bundle pinch(String sessionId, @nullable String agentId, long controlEpoch, long foregroundEpoch, long inputSequence,
        in float[] from, in float[] to, @nullable IOxSecondaryDisplayGestureObserver observer) = 12;
    Bundle switchApp(String sessionId, @nullable String agentId, long controlEpoch, String component, in Surface surface) = 13;
    Bundle cancelInput(String sessionId, String agentId, long controlEpoch, long inputSequence) = 14;
    void destroy() = 16777114;
}
