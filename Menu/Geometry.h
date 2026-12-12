#pragma once
#import "Motion.h"
#include <algorithm>
#include <cmath>

namespace motion {
// Store fractions of the safe area, independent of screen density and keyboard.
struct Geometry {
    CGRect area, frame;
    float zoom;
    int orientation;
    enum Handle { None=0, Left=1, Right=2, Bottom=4, Title=8 };

    static Geometry fit(CGRect safe, bool portrait, const Settings& settings) {
        CGRect area=CGRectInset(safe,4,4);
        double w=area.size.width, h=area.size.height;
        CGRect saved=settings.layout[portrait];
        CGRect frame;
        if (CGRectIsEmpty(saved)) {
            // Center directly in points. A fraction round trip before ceil()
            // can otherwise push an integer edge one point to the right.
            double width=std::min(w,portrait ? 460. : 458.);
            double height=std::min(h,portrait ? width*1.35 : 373.);
            frame=CGRectMake(area.origin.x+(w-width)*.5,area.origin.y+(h-height)*.5,width,height);
        } else {
            double width=std::clamp(saved.size.width,.70,1.)*w;
            double height=std::clamp(saved.size.height,std::min(1.,260./h),1.)*h;
            frame=CGRectMake(area.origin.x+std::clamp(saved.origin.x*w,0.,std::max(0.,w-width)),
                             area.origin.y+std::clamp(saved.origin.y*h,0.,std::max(0.,h-height)),width,height);
        }
        double width=frame.size.width,height=frame.size.height;
        // Scale the complete surface once. Never stretch the glyphs on one axis.
        double scale=.75+.25*std::clamp(settings.scale,0,5);
        double density=std::min({width*scale/(portrait ? 400. : 458.),width/220.,height/300.});
        return {area,frame,float(density),int(portrait)};
    }

    int handle(CGPoint p,bool search) const {
        if (!CGRectContainsPoint(frame,p)) return None;
        double x=p.x-frame.origin.x, y=p.y-frame.origin.y;
        double right=frame.size.width-x, bottom=frame.size.height-y;
        if (y<18*zoom) return right>(search ? 142 : 25)*zoom ? Title : None;
        bool corner=bottom<17 && (right<17 || x<17);
        int edge=(x<7 || (corner && x<17)) ? Left : (right<7 || corner) ? Right : None;
        return edge | (bottom<7 || corner ? Bottom : None);
    }

    CGRect edited(int mode, double dx, double dy) const {
        double w=area.size.width,h=area.size.height;
        double x=frame.origin.x-area.origin.x, y=frame.origin.y-area.origin.y;
        double width=frame.size.width,height=frame.size.height;
        if (mode==Title) {
            x=std::clamp(x+dx,0.,std::max(0.,w-width));
            y=std::clamp(y+dy,0.,std::max(0.,h-height));
        }
        if (mode & Left) {
            double next=std::clamp(x+dx,0.,std::max(0.,x+width-.70*w));
            width+=x-next;
            x=next;
        }
        if (mode & Right) width=std::clamp(width+dx,std::min(.70*w,w-x),w-x);
        if (mode & Bottom) height=std::clamp(height+dy,std::min(260.,h-y),h-y);
        return CGRectMake(x/w,y/h,width/w,height/h);
    }
};
}
