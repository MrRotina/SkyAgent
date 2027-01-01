import Foundation
import CoreGraphics

struct TextEditProof: Equatable {
    let pid:Int32
    let window:Int
    let rect:CGRect
    let editor:CGRect
    let empty:Bool
    let range:CFRange
    static func ==(a:Self,b:Self)->Bool {
        a.pid==b.pid && a.window==b.window && a.rect==b.rect && a.editor==b.editor &&
        a.empty==b.empty && a.range.location==b.range.location && a.range.length==b.range.length
    }
    func eligible(excluding old:Set<Int>)->Bool{
        pid>1 && window>0 && !old.contains(window) &&
        rect.width>100 && rect.height>100 && editor.width>20 && editor.height>20 &&
        [rect.minX,rect.minY,rect.maxX,rect.maxY,editor.minX,editor.minY,editor.maxX,editor.maxY].allSatisfy(\.isFinite) &&
        rect.contains(CGPoint(x:editor.minX+4,y:editor.minY+8))
    }
    func sameTarget(_ b:Self)->Bool{pid==b.pid && window==b.window && rect==b.rect && editor==b.editor}
}

/// A stopped or uncertain trial cannot acquire a new allowance.
struct TextEditTrial {
    enum Phase {case idle, recorded, bound, keyReview, keyPending, typed, mouseReview, mousePending, done, stopped}
    private(set) var phase=Phase.idle
    private var old=Set<Int>()
    private var target:TextEditProof?
    private var issued=0.0
    mutating func record(_ windows:Set<Int>){guard phase == .idle else{return};old=windows;phase = .recorded}
    mutating func bind(_ p:TextEditProof)->Bool{
        guard phase == .recorded,p.eligible(excluding:old),p.empty,p.range.location==0,p.range.length==0 else{return false}
        target=p;phase = .bound;return true
    }
    mutating func prepare(_ p:TextEditProof,now:Double)->Bool{
        guard let t=target,t.sameTarget(p),
              phase == .bound && p.empty || phase == .typed && !p.empty else{stop();return false}
        issued=now;phase = phase == .bound ? .keyReview:.mouseReview;return true
    }
    mutating func consume(_ p:TextEditProof,now:Double)->Bool{
        guard let t=target,t.sameTarget(p),(0...5).contains(now-issued),
              phase == .keyReview && p.empty || phase == .mouseReview && !p.empty else{stop();return false}
        phase = phase == .keyReview ? .keyPending:.mousePending;return true
    }
    mutating func effect(_ p:TextEditProof,exactSample:Bool)->Bool{
        guard let t=target,t.sameTarget(p),p.range.length==0 else{stop();return false}
        if phase == .keyPending && p.empty { return false }
        guard exactSample,!p.empty else{stop();return false}
        if phase == .keyPending && p.range.location==1{phase = .typed;return true}
        if phase == .mousePending && p.range.location==0{phase = .done;return true}
        return false
    }
    mutating func stop(){phase = .stopped}
}
