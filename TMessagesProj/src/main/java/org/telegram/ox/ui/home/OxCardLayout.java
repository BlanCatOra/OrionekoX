package org.telegram.ox.ui.home;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/** Deterministic first-fit packing, independent of Android views and animation coordinates. */
public final class OxCardLayout {
    public static final class Cell {
        public final int column,row,columns,rows;
        Cell(int c,int r,int w,int h){column=c;row=r;columns=w;rows=h;}
    }
    private OxCardLayout() { }
    public static List<Cell> pack(List<OxCardSize> sizes){return pack(sizes,2);}
    public static List<Cell> pack(List<OxCardSize> sizes,int columns) {
        columns=Math.max(1,Math.min(2,columns));
        List<Cell> result=new ArrayList<>();Set<Integer> occupied=new HashSet<>();
        for(OxCardSize size:sizes) {
            int width=Math.min(columns,size.cols),row=0,column=0;
            search:for(;;row++)for(column=0;column<=columns-width;column++) {
                boolean free=true;
                for(int y=row;y<row+size.rows;y++)for(int x=column;x<column+width;x++)
                    if(occupied.contains(y*columns+x))free=false;
                if(free)break search;
            }
            for(int y=row;y<row+size.rows;y++)for(int x=column;x<column+width;x++)occupied.add(y*columns+x);
            result.add(new Cell(column,row,width,size.rows));
        }
        return result;
    }
}
