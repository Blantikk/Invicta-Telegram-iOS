import Foundation

struct InvictaAndroidProfile: Decodable {
    let version: Int
    let sections: Sections

    struct Sections: Decodable {
        let nft_usernames: Selected?
        let nft_number: Selected?
        let local_rating: Amount?
        let local_stars_balance: Amount?
        let nft_gifts: Collection?

        var hasSupportedSections: Bool {
            return self.nft_usernames != nil || self.nft_number != nil || self.local_rating != nil
                || self.local_stars_balance != nil || self.nft_gifts != nil
        }
    }

    struct Selected: Decodable {
        let enabled: Bool
        let selected: String
    }

    struct Amount: Decodable {
        let enabled: Bool
        let value: Int64
    }

    struct Collection: Decodable {
        let gift_library: [Gift]
        let wear_active: Bool?
        let wear_collectible_id: Int64?
    }

    struct Gift: Decodable {
        let title: String?
        let num: Int64?
        let slug: String?
        let unique_id: Int64?
        let pinned_override: Bool?
        let hidden_override: Bool?
    }

    static func parse(_ text: String) -> InvictaAndroidProfile? {
        guard text.utf8.count <= 8 * 1024 * 1024 else {
            return nil
        }
        let payload = text.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            let line = line.trimmingCharacters(in: .whitespaces)
            return line.isEmpty || line.hasPrefix("#") ? nil : line
        }.joined()
        guard let data = Data(base64Encoded: payload),
              let document = try? JSONDecoder().decode(Self.self, from: data),
              document.version == 1, document.sections.hasSupportedSections else {
            return nil
        }
        return document
    }

    func apply(to profile: inout InvictaVisualProfile) {
        if let username = self.sections.nft_usernames {
            profile.username = username.enabled ? String(username.selected.drop(while: { $0 == "@" }).prefix(32)) : ""
        }
        if let number = self.sections.nft_number {
            profile.number = number.enabled ? String(number.selected.prefix(24)) : ""
        }
        if let rating = self.sections.local_rating {
            profile.rating = rating.enabled ? String(rating.value) : ""
        }
        if let stars = self.sections.local_stars_balance {
            profile.stars = stars.enabled ? String(stars.value) : ""
        }
        if let collection = self.sections.nft_gifts {
            profile.gifts = []
            profile.featuredGift = nil
            var firstPinned: UUID?
            for gift in collection.gift_library where gift.hidden_override != true {
                guard let title = gift.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
                    continue
                }
                var entry = InvictaVisualGift()
                entry.name = String(title.prefix(64))
                if let number = gift.num, number > 0 {
                    entry.number = String(number)
                }
                entry.publicGiftSlug = gift.slug.map { String($0.prefix(96)) }
                profile.gifts.append(entry)
                if gift.pinned_override == true && firstPinned == nil {
                    firstPinned = entry.id
                }
                if collection.wear_active == true, let worn = collection.wear_collectible_id, worn > 0, worn == gift.unique_id {
                    profile.featuredGift = entry.id
                }
            }
            profile.featuredGift = profile.featuredGift ?? firstPinned
        }
    }
}
