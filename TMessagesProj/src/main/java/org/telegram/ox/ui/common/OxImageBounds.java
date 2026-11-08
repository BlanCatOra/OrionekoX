package org.telegram.ox.ui.common;

/** Decode budget independent of source dimensions, including panoramas and corrupt metadata. */
public final class OxImageBounds {
    private OxImageBounds() { }

    public static int sampleSize(int width,int height,int targetWidth,int targetHeight) {
        if(width<=0||height<=0)throw new IllegalArgumentException("Invalid image dimensions");
        long w=Math.max(1,Math.min(4096,targetWidth));
        long h=Math.max(1,Math.min(4096,targetHeight));
        long pixels=Math.min(8_000_000L,w*h*2);
        int sample=1;
        while(sample<(1<<30) && (width/(long)sample>w*2 || height/(long)sample>h*2
                || (width/(long)sample)*(height/(long)sample)>pixels))sample*=2;
        return sample;
    }
}
