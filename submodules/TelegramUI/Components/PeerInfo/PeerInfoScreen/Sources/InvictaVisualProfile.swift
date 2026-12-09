import Foundation

struct InvictaVisualGift: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var number = ""
    var model = ""
    var backdrop = ""
    var symbol = ""
    var publicGiftSlug: String?

    var publicGiftURL: String? {
        guard let reference = self.publicGiftSlug?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return nil
        }
        let prefix = "https://t.me/nft/"
        let slug = reference.hasPrefix(prefix) ? String(reference.dropFirst(prefix.count)) : reference
        guard slug.range(of: "^[A-Za-z][A-Za-z0-9]{0,62}-[0-9]{1,14}$", options: .regularExpression) != nil else {
            return nil
        }
        return prefix + slug
    }

    var attributes: String {
        return [self.model, self.backdrop, self.symbol].filter { !$0.isEmpty }.joined(separator: " · ")
    }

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
    var showInMyProfile: Bool?
    var stars = ""
    var gram = ""
    var gifts: [InvictaVisualGift] = []
    var featuredGift: UUID?

    var orderedGifts: [InvictaVisualGift] {
        let featured = self.gifts.first(where: { $0.id == self.featuredGift })
        return (featured.map { [$0] } ?? []) + self.gifts.filter { $0.id != self.featuredGift }
    }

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
