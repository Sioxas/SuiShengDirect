import Foundation
@main struct Test {
 static func main() async throws {
   let rows = Lyrics.parse("[offset:+100]\n[00:01.55][00:03:005]臺灣夢裡\n[00:02]作詞：某\n[00:04]風雲\n[11:31]外",duration:90)
   precondition(rows.map(\.time)==[1.45,2.905,3.9] && rows.map(\.text)==["台湾梦里","台湾梦里","风云"])
   let first = Lyrics.Track(title:"書裡說",artist:"魚兒七",duration:266)
   precondition(!first.matches("书里说",["其他"],266000) && !first.matches("书里说DJ",["鱼儿七"],266000) && !first.matches("书里说",["鱼儿七"],243000))
   print("LRC / simplification / matching OK")
   for track in [first,.init(title:"花蛊",artist:"一只白羊",duration:232),.init(title:"如果我们在余生相遇·双鱼座",artist:"是二哈ya, RE-D",duration:273),.init(title:"择日飞仙",artist:"朱旭BooBoo, 王朝1982",duration:200)] {
     do {print(track.title,"NE",try await Lyrics.netease(track)?.lines.count ?? 0)}catch{print(error)}
     do {print(track.title,"KG",try await Lyrics.kugou(track)?.lines.count ?? 0)}catch{print(error)}
   }
 }
}
