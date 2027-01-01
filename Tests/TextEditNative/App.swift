import AppKit
import ApplicationServices

private final class EditPanel:NSPanel{
 override var canBecomeKey:Bool{false}
 override var canBecomeMain:Bool{false}
}

@main @MainActor final class TextEditAcceptance:NSObject,NSApplicationDelegate,NSWindowDelegate{
 private var panel:EditPanel!
 private let label=NSTextField(wrappingLabelWithString:"先记录旧窗口，再由操作员新建空白TextEdit文档。")
 private var trial=TextEditTrial()
 private var baseline=Set<Int>()
 private var recordedPID:Int32?
 private var bound:TextEditProof?
 private var element:AXUIElement?
 private var deadline=0.0
 private var timer:Timer?
 private var submitted=false
 static func main(){
  let app=NSApplication.shared;app.setActivationPolicy(.accessory)
  let owner=TextEditAcceptance();app.delegate=owner
  withExtendedLifetime(owner){app.run()}
 }
 func applicationDidFinishLaunching(_ n:Notification){
  guard Bundle.main.bundleIdentifier=="com.skyagent.texteditacceptance",CommandLine.arguments.count==1,
        NSScreen.screens.count==1,let area=NSScreen.screens.first?.visibleFrame else{NSApp.terminate(nil);return}
  panel=EditPanel(contentRect:CGRect(x:area.midX-330,y:area.maxY-160,width:660,height:125),
                 styleMask:[.nonactivatingPanel,.titled,.closable],backing:.buffered,defer:false)
  panel.title="SkyAgent · 仅新建空白TextEdit · 不保存"
  panel.isReleasedWhenClosed=false;panel.delegate=self;panel.level = .floating;panel.hidesOnDeactivate=false
  let buttons:[(String,Selector)]=[("记录创建前窗口",#selector(record)),("绑定新空白文档",#selector(bindNewDocument)),
      ("准备当前一步",#selector(prepare)),("确认一次真实操作",#selector(confirm)),("停止",#selector(stop))]
  for (i,item) in buttons.enumerated(){
   let b=NSButton(title:item.0,target:self,action:item.1)
   b.frame=CGRect(x:10+i*130,y:85,width:125,height:27);panel.contentView?.addSubview(b)
  }
  label.frame=CGRect(x:12,y:8,width:630,height:68);panel.contentView?.addSubview(label)
  panel.orderFrontRegardless()
  timer=Timer.scheduledTimer(timeInterval:0.08,target:self,selector:#selector(tick),userInfo:nil,repeats:true)
  RunLoop.main.add(timer!,forMode:.common)
 }
 private func attr(_ e:AXUIElement,_ name:String)->CFTypeRef?{
  var v:CFTypeRef?;guard AXUIElementCopyAttributeValue(e,name as CFString ,&v) == .success else{return nil};return v
 }
 private func rect(_ e:AXUIElement)->CGRect?{
  guard let p=attr(e,kAXPositionAttribute),let s=attr(e,kAXSizeAttribute),
        CFGetTypeID(p)==AXValueGetTypeID(),CFGetTypeID(s)==AXValueGetTypeID() else{return nil}
  var origin=CGPoint.zero,size=CGSize.zero
  guard AXValueGetValue(p as! AXValue,.cgPoint,&origin),AXValueGetValue(s as! AXValue,.cgSize,&size) else{return nil}
  return CGRect(origin:origin,size:size)
 }
 private func windows()->[[String:Any]]{
  guard let all=CGWindowListCopyWindowInfo([.optionAll,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else{return []}
  let pids=Set(NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.TextEdit").map{Int($0.processIdentifier)})
  return all.filter{pids.contains(($0[kCGWindowOwnerPID as String] as? Int) ?? -1) && ($0[kCGWindowLayer as String] as? Int)==0}
 }
 @objc private func record(){
  guard trial.phase == .idle else{return}
  guard let app=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.TextEdit").first,
        app.isFinishedLaunching,app.executableURL?.path=="/System/Applications/TextEdit.app/Contents/MacOS/TextEdit"
  else{label.stringValue="请先正常打开系统TextEdit，等启动完成，再记录旧窗口编号。未读文档。";return}
  recordedPID=app.processIdentifier
  baseline=Set(windows().compactMap{$0[kCGWindowNumber as String] as? Int})
  trial.record(baseline);label.stringValue="已只记录TextEdit窗口编号。现在新建不保存的空白文档，再绑定。"
 }
 private func sample()->(TextEditProof,String)?{
  guard AXIsProcessTrusted(),CGPreflightPostEventAccess(),
        let app=NSWorkspace.shared.frontmostApplication,app.bundleIdentifier=="com.apple.TextEdit",
        app.processIdentifier==recordedPID,
        app.executableURL?.path=="/System/Applications/TextEdit.app/Contents/MacOS/TextEdit" else{return nil}
  let ax=AXUIElementCreateApplication(app.processIdentifier)
  guard let rawWindow=attr(ax,kAXFocusedWindowAttribute),CFGetTypeID(rawWindow)==AXUIElementGetTypeID(),
        let rawFocus=attr(ax,kAXFocusedUIElementAttribute),CFGetTypeID(rawFocus)==AXUIElementGetTypeID() else{return nil}
  let window=rawWindow as! AXUIElement,focus=rawFocus as! AXUIElement
  guard let frame=rect(window),
        let item=windows().first(where:{
            guard let raw=$0[kCGWindowBounds as String] as? [String:Any],let r=CGRect(dictionaryRepresentation:raw as CFDictionary) else{return false}
            return abs(r.minX-frame.minX)<1 && abs(r.minY-frame.minY)<1 && abs(r.width-frame.width)<1 && abs(r.height-frame.height)<1
        }),let number=item[kCGWindowNumber as String] as? Int,!baseline.contains(number),
        attr(window,kAXDocumentAttribute)==nil,
        (attr(focus,kAXRoleAttribute) as? String)==kAXTextAreaRole,
        let parent=attr(focus,kAXWindowAttribute),CFEqual(parent,window),let editor=rect(focus),
        attr(window,kAXModalAttribute) as? Bool != true else{return nil}
  // Read text only after new-window exclusion, exact app and focused-window checks.
  if let element=element,!CFEqual(element,focus){return nil}
  guard let text=attr(focus,kAXValueAttribute) as? String,text.utf8.count<=1,
        text.isEmpty || text=="x",
        let value=attr(focus,kAXSelectedTextRangeAttribute),CFGetTypeID(value)==AXValueGetTypeID() else{return nil}
  var range=CFRange()
  guard AXValueGetValue(value as! AXValue,.cfRange,&range) else{return nil}
  let p=TextEditProof(pid:app.processIdentifier,window:number,rect:frame,editor:editor,empty:text.isEmpty,range:range)
  guard p.eligible(excluding:baseline),bound.map({$0.sameTarget(p)}) ?? true else{return nil}
  if element==nil{element=focus}
  return(p,text)
 }
 @objc private func bindNewDocument(){
  guard trial.phase == .recorded,let (p,_)=sample(),trial.bind(p) else{label.stringValue="未绑定：需要本轮新建、未保存、空白且前台的TextEdit编辑区，以及本App AX/Post。";return}
  bound=p;label.stringValue="已绑定唯一新空白窗口。第一步只输入 x；第二步仅点击首行开头核对光标。"
 }
 @objc private func prepare(){
  guard let (p,_)=sample(),trial.prepare(p,now:ProcessInfo.processInfo.systemUptime) else{stop();return}
  label.stringValue=trial.phase == .keyReview ? "五秒内确认一次输入 x。只在新空白文档，不保存。":"五秒内确认一次首行开头点击。预期光标从1变0。"
 }
 @objc private func confirm(){
  guard let (p,_)=sample(),trial.consume(p,now:ProcessInfo.processInfo.systemUptime) else{stop();return}
  let down,up:CGEvent
  if trial.phase == .keyPending{
   guard let a=CGEvent(keyboardEventSource:nil,virtualKey:7,keyDown:true),
         let b=CGEvent(keyboardEventSource:nil,virtualKey:7,keyDown:false) else{stop();return}
   var x:UniChar=120
   a.keyboardSetUnicodeString(stringLength:1,unicodeString:&x);b.keyboardSetUnicodeString(stringLength:1,unicodeString:&x)
   down=a;up=b
  }else{
   let screen=CGPoint(x:p.editor.minX+4,y:p.editor.minY+8)
   guard NSWindow.windowNumber(at:CGPoint(x:screen.x,y:NSScreen.screens[0].frame.height-screen.y),belowWindowWithWindowNumber:0)==p.window,
         let pair=LocalMouseEvents.make(window:p.window,
           pointInWindow:CGPoint(x:screen.x-p.rect.minX,y:p.rect.maxY-screen.y),token:Int64.random(in:1...Int64.max))
   else{stop();return}
   down=pair.down;up=pair.up
  }
  for e in [down,up]{e.flags=[]}
  guard let (last,_)=sample(),p.sameTarget(last),NSWorkspace.shared.frontmostApplication?.processIdentifier==p.pid else{stop();return}
  submitted=true;deadline=ProcessInfo.processInfo.systemUptime+1.5
  down.postToPid(p.pid);up.postToPid(p.pid)
  label.stringValue="已提交一次，等待新文档的实际内容或选择范围变化；不会重放。"
 }
 @objc private func tick(){
  guard trial.phase == .keyPending || trial.phase == .mousePending else{return}
  guard let (p,text)=sample() else{stop();return}
  if trial.effect(p,exactSample:text=="x"){
   submitted=false
   label.stringValue=trial.phase == .typed ? "PASS 实际新文档为 x、光标1。可单独准备鼠标测试。":"PASS 新文档保持 x，实际光标从1变0。请关闭文档，不保存。"
  }else if ProcessInfo.processInfo.systemUptime>deadline{stop()}
 }
 @objc private func stop(){
  trial.stop();timer?.invalidate()
  label.stringValue=submitted ? "UNKNOWN 已停止，未核实效果；禁止重放。":"已停止，不发新事件。"
 }
 func windowWillClose(_ n:Notification){stop();NSApp.terminate(nil)}
}
