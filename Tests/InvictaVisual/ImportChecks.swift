import Foundation

@main
struct InvictaVisualImportChecks {
    static func main() {
        let android = """
        {"version":1,"sections":{"nft_usernames":{"enabled":true,"selected":"@invicta"},
        "nft_number":{"enabled":true,"selected":"+888 1234 5678"},"local_rating":{"enabled":false,"value":10},
        "local_stars_balance":{"enabled":true,"value":123},
        "nft_gifts":{"wear_active":true,"wear_collectible_id":42,"gift_library":[
            {"title":"First","num":1,"pinned_override":true},
            {"title":"Worn","num":2,"unique_id":42,"slug":"Worn-2"},
            {"title":"Hidden","hidden_override":true}]}}}
        """
        let text = "# Chimera NFT profile\n\n" + Data(android.utf8).base64EncodedString()
        guard let imported = InvictaAndroidProfile.parse(text) else {
            fatalError("Expected the Android version 1 profile to import")
        }
        var document = InvictaVisualDocument()
        document.profile.username = "previous"
        document.profile.gram = "12"
        document.profile.rating = "80"
        document.backup = document.profile
        imported.apply(to: &document.profile)
        precondition(document.profile.username == "invicta")
        precondition(document.profile.number == "+888 1234 5678")
        precondition(document.profile.rating.isEmpty)
        precondition(document.profile.stars == "123" && document.profile.gram == "12")
        precondition(document.profile.orderedGifts.map(\.name) == ["Worn", "First"])
        precondition(document.profile.orderedGifts.first?.publicGiftURL == "https://t.me/nft/Worn-2")
        if let worn = document.profile.featuredGift {
            document.profile.removeGift(id: worn)
        }
        precondition(document.profile.featuredGift == nil && document.profile.gifts.count == 1)
        document.restoreBackup()
        precondition(document.profile.username == "previous" && document.backup?.username == "invicta")
        precondition(InvictaAndroidProfile.parse("!invalid base64") == nil)
        let unsupported = android.replacingOccurrences(of: "\"version\":1", with: "\"version\":2")
        precondition(InvictaAndroidProfile.parse(Data(unsupported.utf8).base64EncodedString()) == nil)
        print("Invicta import and backup checks passed")
    }
}
