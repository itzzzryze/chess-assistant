#pragma once
#import <UIKit/UIKit.h>

enum { Q_BRILLIANT, Q_GREAT, Q_CRITICAL, Q_BEST, Q_EXCELLENT, Q_GOOD, Q_BOOK, Q_FORCED,
       Q_INACC, Q_MISS, Q_MISTAKE, Q_BLUNDER, Q_COUNT };
NSString *qName(int grade);
UIColor *qColor(int grade);
UIView *CHGradeBadge(int grade, CGFloat size);
void CHPlaceBadge(UIView *badge, UIView *board, int square, BOOL flipped);
NSString *CHScoreText(double whitePawns, int whiteMate, BOOL percent, double whiteFraction);
NSString *CHResultText(UIView *dialog, NSInteger player);

@interface CHScoreStrip : UIView
- (BOOL)placeAbove:(UIView *)board fraction:(double)white text:(NSString *)text;
@end

#include "Tempo.h"
// Local grades use the played move and change in estimated winning chances.
inline int CHGradeMove(double before, double after, double runnerUpGap, const autoplay::Decision& move) {
    double loss = before - after;
    if (move.legal == 1) return Q_FORCED;
    if (move.familiar && loss <= 2) return Q_BOOK;
    if (loss <= .5) {
        if (move.materialOffer && after >= 45) return Q_BRILLIANT;
        if (runnerUpGap >= 1.5) return move.inCheck || move.riskyExchange ? Q_CRITICAL : Q_GREAT;
        return Q_BEST;
    }
    if (loss <= 2) return Q_EXCELLENT;
    if (loss <= 5) return Q_GOOD;
    if (before >= 75 && after >= 40 && after <= 55) return Q_MISS;
    if (loss <= 10) return Q_INACC;
    return loss <= 20 ? Q_MISTAKE : Q_BLUNDER;
}
