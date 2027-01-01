import Foundation
@main enum TextEditChecks{
 static func main(){
  func proof(_ id:Int=8,_ x:CGFloat=50,_ empty:Bool=true,_ caret:Int=0)->TextEditProof{
   TextEditProof(pid:99,window:id,rect:CGRect(x:x,y:50,width:500,height:500),
    editor:CGRect(x:x+20,y:100,width:450,height:350),empty:empty,range:CFRange(location:caret,length:0))
  }
  var old=TextEditTrial();old.record([8]);precondition(!old.bind(proof()))
  var privateDoc=TextEditTrial();privateDoc.record([]);precondition(!privateDoc.bind(proof(8,50,false,1)))
  var t=TextEditTrial();t.record([1,2])
  precondition(t.bind(proof()) && t.prepare(proof(),now:1) && t.consume(proof(),now:1.1))
  precondition(!t.effect(proof(),exactSample:false) && t.phase == .keyPending)
  precondition(t.effect(proof(8,50,false,1),exactSample:true) && t.phase == .typed)
  precondition(t.prepare(proof(8,50,false,1),now:2) && t.consume(proof(8,50,false,1),now:2.1))
  precondition(!t.effect(proof(8,50,false,1),exactSample:true))
  precondition(t.effect(proof(8,50,false,0),exactSample:true) && t.phase == .done)
  precondition(!t.prepare(proof(),now:3) && t.phase == .stopped)
  for bad in [proof(9),proof(8,51)]{
   var a=TextEditTrial();a.record([]);precondition(a.bind(proof()))
   precondition(a.prepare(proof(),now:1) && !a.consume(bad,now:1.1))
   precondition(!a.prepare(proof(),now:2))
  }
  var expired=TextEditTrial();expired.record([]);precondition(expired.bind(proof()))
  precondition(expired.prepare(proof(),now:1) && !expired.consume(proof(),now:7))
  var cancelled=TextEditTrial();cancelled.record([]);precondition(cancelled.bind(proof()))
  cancelled.stop();precondition(!cancelled.prepare(proof(),now:1))
  print("PASS new unsaved empty target, no old-window binding, one-use keyboard/mouse phases, delayed effect, target/geometry/expiry/stop refusal. No App or input.")
 }
}
