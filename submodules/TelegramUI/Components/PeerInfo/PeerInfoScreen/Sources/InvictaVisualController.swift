import Foundation
import UIKit
import Display
import AccountContext
import ItemListUI
import PresentationDataUtils
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

final class InvictaVisualStore {
    private static let stores = NSMapTable<NSString, InvictaVisualStore>.strongToWeakObjects()

    static func forAccount(_ context: AccountContext) -> InvictaVisualStore {
        let key = "invicta.visual.v1.\(context.account.id.int64)"
        let cacheKey = key as NSString
        if let store = self.stores.object(forKey: cacheKey) {
            return store
        }
        let store = InvictaVisualStore(key: key)
        self.stores.setObject(store, forKey: cacheKey)
        return store
    }
    private let key: String
    private(set) var document: InvictaVisualDocument
    let updates: ValuePromise<InvictaVisualDocument>

    private init(key: String) {
        self.key = key
        let saved = UserDefaults.standard.data(forKey: key)
        let document = saved.flatMap { try? JSONDecoder().decode(InvictaVisualDocument.self, from: $0) } ?? InvictaVisualDocument()
        self.document = document
        self.updates = ValuePromise(document, ignoreRepeated: true)
    }

    func update(_ edit: (inout InvictaVisualDocument) -> Void) {
        var document = self.document
        edit(&document)
        guard document != self.document, let data = try? JSONEncoder().encode(document) else {
            return
        }
        UserDefaults.standard.set(data, forKey: self.key)
        self.document = document
        self.updates.set(document)
    }
}

private struct InvictaVisualRow: ItemListNodeEntry {
    enum Content: Equatable {
        case header(String)
        case note(String)
        case disclosure(String, String, navigates: Bool)
        case input(String, String, ItemListSingleLineInputItemType, Int)
        case toggle(String, Bool)
        case action(String, destructive: Bool, enabled: Bool)
    }

    let stableId: String
    var id: String { return self.stableId }
    let index: Int
    let section: ItemListSectionId
    let content: Content

    static func < (lhs: Self, rhs: Self) -> Bool {
        return lhs.index < rhs.index
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let actions = arguments as! InvictaVisualActions
        switch self.content {
        case let .header(title):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: title, sectionId: self.section)
        case let .note(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .disclosure(title, value, navigates):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: value, labelStyle: .multilineDetailText, sectionId: self.section, style: .blocks, disclosureStyle: navigates ? .arrow : .none, action: navigates ? { actions.select(self.id) } : nil)
        case let .input(title, value, type, limit):
            return ItemListSingleLineInputItem(
                presentationData: presentationData,
                systemStyle: .glass,
                title: NSAttributedString(string: title, attributes: [
                    .foregroundColor: presentationData.theme.list.itemPrimaryTextColor,
                    .font: Font.regular(17.0)
                ]),
                text: value,
                placeholder: "—",
                type: type,
                alignment: .right,
                clearType: .onFocus,
                maxLength: limit,
                sectionId: self.section,
                textUpdated: { actions.edit(self.id, $0) },
                action: {}
            )
        case let .toggle(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { actions.toggle(self.id, $0) })
        case let .action(title, destructive, enabled):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: enabled ? (destructive ? .destructive : .generic) : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                if enabled {
                    actions.select(self.id)
                }
            })
        }
    }
}

private struct InvictaVisualActions {
    var select: (String) -> Void = { _ in }
    var edit: (String, String) -> Void = { _, _ in }
    var toggle: (String, Bool) -> Void = { _, _ in }
}

private struct InvictaVisualRows {
    private(set) var entries: [InvictaVisualRow] = []

    mutating func add(_ id: String, _ section: ItemListSectionId, _ content: InvictaVisualRow.Content) {
        self.entries.append(InvictaVisualRow(stableId: id, index: self.entries.count, section: section, content: content))
    }
}

private enum InvictaVisualScreen {
    case menu
    case visual
    case preview
    case gift(InvictaVisualGift)
}

func invictaSettingsController(context: AccountContext) -> ViewController {
    return invictaVisualController(context: context, store: InvictaVisualStore.forAccount(context), screen: .menu)
}

private func invictaVisualController(context: AccountContext, store: InvictaVisualStore, screen: InvictaVisualScreen) -> ViewController {
    weak var controller: ItemListController?
    var cloudLoading = false
    var draft = InvictaVisualGift()
    if case let .gift(gift) = screen {
        draft = gift
    }
    let giftDraft = ValuePromise(draft, ignoreRepeated: true)

    let actions = InvictaVisualActions(
        select: { id in
            guard let controller else {
                return
            }
            switch screen {
            case .menu:
                controller.push(invictaVisualController(context: context, store: store, screen: .visual))
            case .preview:
                break
            case .visual:
                switch id {
                case "preview":
                    controller.push(invictaVisualController(context: context, store: store, screen: .preview))
                case "telegramOwnedGifts":
                    let accountPeer = context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
                    let _ = (accountPeer |> take(1) |> deliverOnMainQueue).startStandalone(next: { [weak controller] peer in
                        guard let peer else {
                            return
                        }
                        Task { @MainActor [weak controller] in
                            guard let controller, controller.navigationController?.topViewController === controller else {
                                return
                            }
                            context.sharedContext.pushPeerInfoController(context: context, peer: peer, mode: .myProfileGifts, source: controller, push: { [weak controller] giftProfile in
                                controller?.push(giftProfile)
                            })
                        }
                    })
                case "telegramSendGift":
                    let _ = (context.account.stateManager.contactBirthdays
                    |> take(1)
                    |> deliverOnMainQueue).startStandalone(next: { [weak controller] birthdays in
                        guard let controller, controller.navigationController?.topViewController === controller else {
                            return
                        }
                        let gifts = context.sharedContext.makePremiumGiftController(context: context, source: .settings(birthdays), completion: nil)
                        controller.push(gifts)
                    })
                case "newGift":
                    controller.push(invictaVisualController(context: context, store: store, screen: .gift(InvictaVisualGift())))
                case "backup":
                    store.update { $0.backup = $0.profile }
                case "restore":
                    store.update { $0.restoreBackup() }
                case "importAndroidProfile":
                    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                    guard let text = UIPasteboard.general.string, let source = InvictaAndroidProfile.parse(text) else {
                        controller.present(textAlertController(context: context, title: "Не удалось прочитать профиль", text: "Скопируй содержимое файла .profile из ChimeraNFT и попробуй снова.", actions: [
                            TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                        ]), in: .window(.root))
                        return
                    }
                    invictaConfirmProfileImport(source, context: context, store: store, controller: controller)
                case "cloudArchive":
                    guard !cloudLoading else {
                        return
                    }
                    cloudLoading = true
                    Task { @MainActor [weak controller] in
                        defer { cloudLoading = false }
                        do {
                            let source = try await InvictaCloudArchive.fetch(context: context)
                            if let controller, controller.navigationController?.topViewController === controller {
                                invictaConfirmProfileImport(source, context: context, store: store, controller: controller)
                            }
                        } catch {
                            guard let controller, controller.navigationController?.topViewController === controller else {
                                return
                            }
                            let message: String
                            switch error {
                            case InvictaCloudArchiveError.noArchive:
                                message = "В этом аккаунте пока нет серверной копии."
                            case InvictaCloudArchiveError.authorisation:
                                message = "Сервер не подтвердил авторизацию через бота InvictaGram."
                            case InvictaCloudArchiveError.invalidArchive:
                                message = "В серверной копии нет поддерживаемого профиля."
                            default:
                                message = "Маршрут архива сейчас недоступен."
                            }
                            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                            controller.present(textAlertController(context: context, title: "Копия с сервера Invicta", text: message, actions: [
                                TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                            ]), in: .window(.root))
                        }
                    }
                default:
                    guard let giftId = UUID(uuidString: id) else {
                        return
                    }
                    if let gift = store.document.profile.gifts.first(where: { $0.id == giftId }) {
                        controller.push(invictaVisualController(context: context, store: store, screen: .gift(gift)))
                    }
                }
            case .gift:
                switch id {
                case "saveGift":
                    var gift = draft
                    gift.name = gift.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !gift.name.isEmpty else {
                        return
                    }
                    store.update { $0.profile.saveGift(gift) }
                    let _ = controller.navigationController?.popViewController(animated: true)
                case "deleteGift":
                    let gift = draft
                    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                    controller.present(textAlertController(context: context, title: "Удалить подарок?", text: gift.displayName, actions: [
                        TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                        TextAlertAction(type: .defaultAction, title: "Удалить", action: { [weak controller] in
                            store.update { $0.profile.removeGift(id: gift.id) }
                            let _ = controller?.navigationController?.popViewController(animated: true)
                        })
                    ]), in: .window(.root))
                case "featureGift":
                    let giftId = draft.id
                    store.update { document in
                        if document.profile.featuredGift == giftId {
                            document.profile.featuredGift = nil
                        } else if document.profile.gifts.contains(where: { $0.id == giftId }) {
                            document.profile.featuredGift = giftId
                        }
                    }
                default:
                    break
                }
            }
        },
        edit: { id, text in
            if case .gift = screen {
                switch id {
                case "giftName": draft.name = text
                case "giftNumber": draft.number = text
                case "giftModel": draft.model = text
                case "giftBackdrop": draft.backdrop = text
                case "giftSymbol": draft.symbol = text
                case "giftSlug": draft.publicGiftSlug = text
                default: return
                }
                giftDraft.set(draft)
            } else {
                store.update { document in
                    switch id {
                    case "username": document.profile.username = text
                    case "number": document.profile.number = text
                    case "rating": document.profile.rating = text
                    case "channel": document.profile.channel = text
                    case "stars": document.profile.stars = text
                    case "gram": document.profile.gram = text
                    default: break
                    }
                }
            }
        },
        toggle: { id, value in
            switch id {
            case "premium":
                store.update { $0.profile.premiumBadge = value }
            case "showInMyProfile":
                store.update { $0.profile.showInMyProfile = value }
            default:
                break
            }
        }
    )

    let signal = combineLatest(context.sharedContext.presentationData, store.updates.get(), giftDraft.get())
    |> deliverOnMainQueue
    |> map { presentationData, document, gift -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let (title, entries) = invictaVisualEntries(screen: screen, document: document, draft: gift)
        let presentation = ItemListPresentationData(presentationData)
        let controllerState = ItemListControllerState(presentationData: presentation, title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: presentation, entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, actions))
    }
    let result = ItemListController(context: context, state: signal)
    controller = result
    return result
}

private func invictaVisualEntries(screen: InvictaVisualScreen, document: InvictaVisualDocument, draft: InvictaVisualGift) -> (String, [InvictaVisualRow]) {
    let profile = document.profile
    let freeText = ItemListSingleLineInputItemType.regular(capitalization: false, autocorrection: false)
    var rows = InvictaVisualRows()
    let title: String
    switch screen {
    case .menu:
        title = "Invicta"
        rows.add("visual", 0, .disclosure("Визуал", "", navigates: true))
    case .visual:
        title = "Визуал"
        rows.add("preview", 0, .disclosure("Предпросмотр профиля", "", navigates: true))
        rows.add("showInMyProfile", 0, .toggle("Показывать в моём профиле", profile.showInMyProfile == true))
        rows.add("localNote", 0, .note("Оформление Invicta хранится на этом устройстве. Включи показ, чтобы увидеть его в своём профиле."))
        rows.add("profileHeader", 1, .header("NFT-профиль"))
        rows.add("username", 1, .input("Имя пользователя", profile.username, .username, 32))
        rows.add("number", 1, .input("Номер профиля", profile.number, freeText, 24))
        rows.add("rating", 1, .input("Рейтинг", profile.rating, .number, 9))
        rows.add("channel", 1, .input("Закреплённый канал", profile.channel, freeText, 64))
        rows.add("premium", 1, .toggle("Значок Premium", profile.premiumBadge))
        rows.add("giftsHeader", 2, .header("Коллекционные подарки"))
        for gift in profile.gifts {
            let label = profile.featuredGift == gift.id ? "Закреплён" : ""
            rows.add(gift.id.uuidString, 2, .disclosure(gift.displayName, label, navigates: true))
        }
        rows.add("newGift", 2, .action("Добавить подарок", destructive: false, enabled: true))
        rows.add("balanceHeader", 3, .header("Баланс для предпросмотра"))
        rows.add("stars", 3, .input("Stars", profile.stars, .number, 12))
        rows.add("gram", 3, .input("GRAM", profile.gram, .decimal, 18))
        rows.add("telegramGiftHeader", 4, .header("Подарки Telegram"))
        rows.add("telegramOwnedGifts", 4, .disclosure("Мои подарки Telegram", "", navigates: true))
        rows.add("telegramSendGift", 4, .disclosure("Отправить подарок Telegram", "", navigates: true))
        rows.add("backupHeader", 5, .header("Резервная копия"))
        rows.add("cloudArchive", 5, .action("Загрузить копию с сервера Invicta", destructive: false, enabled: true))
        rows.add("importAndroidProfile", 5, .action("Вставить .profile из ChimeraNFT", destructive: false, enabled: true))
        rows.add("backup", 5, .action(document.backup == nil ? "Сохранить копию" : "Обновить копию", destructive: false, enabled: document.backup != profile))
        rows.add("restore", 5, .action("Восстановить копию", destructive: false, enabled: document.backup != nil && document.backup != profile))
        if document.backup != nil {
            rows.add("backupNote", 5, .note("При восстановлении текущий профиль сохраняется в копии."))
        }
    case .preview:
        title = "Предпросмотр профиля"
        rows.add("previewNote", 0, .note("Локальный предпросмотр Invicta"))
        rows.add("username", 1, .disclosure("Имя пользователя", profile.username.isEmpty ? "—" : "@\(profile.username)", navigates: false))
        rows.add("number", 1, .disclosure("Коллекционный номер", profile.number.isEmpty ? "—" : profile.number, navigates: false))
        rows.add("rating", 1, .disclosure("Рейтинг", profile.rating.isEmpty ? "—" : profile.rating, navigates: false))
        rows.add("channel", 1, .disclosure("Закреплённый канал", profile.channel.isEmpty ? "—" : profile.channel, navigates: false))
        if profile.premiumBadge {
            rows.add("premium", 1, .disclosure("Значок", "★ Premium", navigates: false))
        }
        rows.add("giftsHeader", 2, .header("Подарки"))
        for gift in profile.orderedGifts {
            rows.add(gift.id.uuidString, 2, .disclosure(gift.displayName, gift.attributes, navigates: false))
        }
        if profile.gifts.isEmpty {
            rows.add("noGifts", 2, .note("Коллекционных подарков пока нет."))
        }
        rows.add("balanceHeader", 3, .header("Демонстрационный баланс"))
        rows.add("stars", 3, .disclosure("Stars", profile.stars.isEmpty ? "0" : profile.stars, navigates: false))
        rows.add("gram", 3, .disclosure("GRAM", profile.gram.isEmpty ? "0" : profile.gram, navigates: false))
    case .gift:
        title = "Коллекционный подарок"
        rows.add("giftName", 0, .input("Название", draft.name, freeText, 64))
        rows.add("giftNumber", 0, .input("Номер", draft.number, .number, 12))
        rows.add("giftModel", 0, .input("Модель", draft.model, freeText, 64))
        rows.add("giftBackdrop", 0, .input("Фон", draft.backdrop, freeText, 64))
        rows.add("giftSymbol", 0, .input("Узор", draft.symbol, freeText, 64))
        rows.add("giftSlug", 0, .input("Ссылка t.me/nft", draft.publicGiftSlug ?? "", freeText, 96))
        let hasGiftReference = !(draft.publicGiftSlug ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isGiftReferenceValid = !hasGiftReference || draft.publicGiftURL != nil
        if !isGiftReferenceValid {
            rows.add("invalidSlug", 0, .note("Введи ссылку вида https://t.me/nft/PlushPepe-123 или код после /nft/."))
        }
        let existing = profile.gifts.contains(where: { $0.id == draft.id })
        rows.add("saveGift", 1, .action("Сохранить", destructive: false, enabled: isGiftReferenceValid && !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        if existing {
            rows.add("featureGift", 1, .action(profile.featuredGift == draft.id ? "Открепить подарок" : "Закрепить подарок", destructive: false, enabled: true))
            rows.add("deleteGift", 1, .action("Удалить подарок", destructive: true, enabled: true))
        }
    }
    return (title, rows.entries)
}

private func invictaConfirmProfileImport(_ source: InvictaAndroidProfile, context: AccountContext, store: InvictaVisualStore, controller: ItemListController) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    controller.present(textAlertController(context: context, title: "Импортировать профиль ChimeraNFT?", text: "Поддерживаемые разделы заменят текущие данные. Текущий профиль будет сохранён в резервную копию.", actions: [
        TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
        TextAlertAction(type: .defaultAction, title: "Импортировать", action: {
            store.update { document in
                let previousProfile = document.profile
                source.apply(to: &document.profile)
                if document.profile != previousProfile {
                    document.backup = previousProfile
                }
            }
        })
    ]), in: .window(.root))
}
