import Foundation

struct InvictaVisualGift: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var number = ""
    var model = ""
    var backdrop = ""
    var symbol = ""

    var displayName: String {
        if self.number.isEmpty {
            return self.name
        }
        return "\(self.name) #\(self.number)"
    }
}

struct InvictaVisualProfile: Codable, Equatable {
    var username = ""
    var number = ""
    var rating = ""
    var channel = ""
    var premiumBadge = false
    var stars = ""
    var gram = ""
    var gifts: [InvictaVisualGift] = []
    var featuredGift: UUID?

    mutating func saveGift(_ gift: InvictaVisualGift) {
        if let index = self.gifts.firstIndex(where: { $0.id == gift.id }) {
            self.gifts[index] = gift
        } else {
            self.gifts.append(gift)
        }
    }

    mutating func removeGift(id: UUID) {
        self.gifts.removeAll(where: { $0.id == id })
        if self.featuredGift == id {
            self.featuredGift = nil
        }
    }
}

struct InvictaVisualDocument: Codable, Equatable {
    var profile = InvictaVisualProfile()
    var backup: InvictaVisualProfile?

    mutating func restoreBackup() {
        guard let backup = self.backup else {
            return
        }
        self.backup = self.profile
        self.profile = backup
    }
}
