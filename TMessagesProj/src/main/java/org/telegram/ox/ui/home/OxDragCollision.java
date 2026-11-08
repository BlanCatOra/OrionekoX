package org.telegram.ox.ui.home;

/** Dwell + spatial hysteresis: repacking under a stationary finger cannot trigger another swap. */
final class OxDragCollision {
    private String candidate;
    private long since,lastSwap=Long.MIN_VALUE/2;
    private boolean blocked;
    private float left,top,right,bottom;
    void reset(){candidate=null;since=0;lastSwap=Long.MIN_VALUE/2;blocked=false;}
    boolean ready(String hit,float x,float y,long now){
        if(blocked){
            if(x>=left && x<=right && y>=top && y<=bottom){candidate=null;return false;}
            blocked=false;
        }
        if(!java.util.Objects.equals(hit,candidate)){candidate=hit;since=now;}
        return hit!=null && now-since>=85 && now-lastSwap>=180;
    }
    void swapped(float l,float t,float r,float b,long now){
        left=l;top=t;right=r;bottom=b;blocked=true;lastSwap=now;candidate=null;
    }
    void scroll(float deltaY){if(blocked){top-=deltaY;bottom-=deltaY;}}
}
