import Foundation

struct ResourceState: Codable, Equatable, Sendable {
    var money: Float = 0
    var honey: Float = 0
    var pollen: Float = 0
    var beeBread: Float = 0

    mutating func add(_ other: Self) { money += other.money; honey += other.honey; pollen += other.pollen; beeBread += other.beeBread }
    func covers(_ other: Self) -> Bool { money >= other.money && honey >= other.honey && pollen >= other.pollen && beeBread >= other.beeBread }
    mutating func withdraw(_ other: inout Self) {
        let m = min(money, other.money); money -= m; other.money -= m
        let h = min(honey, other.honey); honey -= h; other.honey -= h
        let p = min(pollen, other.pollen); pollen -= p; other.pollen -= p
        let b = min(beeBread, other.beeBread); beeBread -= b; other.beeBread -= b
    }
    mutating func fill(_ other: inout Self, cap: Self) {
        let m = min(max(0, cap.money - money), other.money); money += m; other.money -= m
        let h = min(max(0, cap.honey - honey), other.honey); honey += h; other.honey -= h
        let p = min(max(0, cap.pollen - pollen), other.pollen); pollen += p; other.pollen -= p
        let b = min(max(0, cap.beeBread - beeBread), other.beeBread); beeBread += b; other.beeBread -= b
    }
}
