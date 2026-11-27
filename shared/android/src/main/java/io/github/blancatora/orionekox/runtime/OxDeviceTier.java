package io.github.blancatora.orionekox.runtime;

/** Android 工作负载共用的设备分级与后台整理预算。 */
public enum OxDeviceTier {
    LOW("minimal", 5),
    MID("standard", 15),
    HIGH("full", 30);

    public static final int LOW_RAM_MAX_GB = 3;
    public static final int HIGH_RAM_MIN_GB = 8;
    public static final int LOW_STORAGE_MAX_GB = 4;
    public static final int MID_STORAGE_MAX_GB = 16;

    public final String dreamingTier;
    public final int dreamingMaxMinutes;

    OxDeviceTier(String dreamingTier, int dreamingMaxMinutes) {
        this.dreamingTier = dreamingTier;
        this.dreamingMaxMinutes = dreamingMaxMinutes;
    }

    public static OxDeviceTier classify(int ramGb, int freeStorageGb, boolean hardwareAcceleration) {
        if (ramGb <= LOW_RAM_MAX_GB || freeStorageGb <= LOW_STORAGE_MAX_GB) {
            return LOW;
        }
        if (ramGb >= HIGH_RAM_MIN_GB && freeStorageGb > MID_STORAGE_MAX_GB && hardwareAcceleration) {
            return HIGH;
        }
        return MID;
    }
}
