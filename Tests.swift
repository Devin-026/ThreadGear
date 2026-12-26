#if TEST
import Foundation
@main struct Tests {
  static func main() throws {
    let a = Row(id:"1",title:"A",parent:"Parent",model:"m",effort:"high",speed:"Fast",note:"",project:"P",pid:"p",interactive:true,archived:false,pinned:true,updated:100)
    for q in [0,1,2,3,4,6,7] {precondition(a.matches(q,now:110))}
    precondition(!a.matches(5))
    precondition(!a.matches(1,now:100+8*86400) && a.matches(2,now:100+8*86400))
    precondition(!a.matches(2,now:100+31*86400))
    let m = Model(id:"m",levels:["low","high"],fast:true)
    let preset = Profile(name:"Test",effort:"low",speed:"Normal")
    precondition(preset.diff(a,[m]).contains("low"))
    print("PASS: filters, dates and preview")
  }
}
#endif
