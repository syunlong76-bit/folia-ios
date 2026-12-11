#if STORE_EDITION
import Foundation
import MusicKit
import UIKit

/// v1.10 爱心＋加号真落点（核实见 apple-music-like-playlist.md）。
/// 加号三项真接 MusicKit：加资料库 / 加歌单（只列资料库
/// 歌单，编辑精选加歌失败给明确提示）/ 建歌单。
/// 爱心先本地「我喜欢」集合（LikesStore 唯一真源，可播
/// 可取消，墙面有入口），点亮顺带加资料库；不冒充同步
/// Apple Music 最爱（需开发者账号 developer token，
/// 账号后升级 POST /v1/me/favorites）。全程桥日志。
enum StoreLikePlus {

    /// 条目 id（am_song_X / am_X）→ 目录 Song。
    static func fetchSong(entryId: String) async -> Song? {
        var raw = entryId
        if raw.hasPrefix("am_song_") { raw = String(raw.dropFirst(8)) }
        else if raw.hasPrefix("am_") { raw = String(raw.dropFirst(3)) }
        else { return nil }
        do {
            let req = MusicCatalogResourceRequest<Song>(
                matching: \.id, equalTo: MusicItemID(raw))
            let resp = try await req.response()
            return resp.items.first
        } catch {
            Breadcrumbs.log("store.likeplus fetch failed id=\(entryId) "
                + "error=\(error.localizedDescription)")
            return nil
        }
    }

    /// 爱心点亮顺带加资料库（本地我喜欢为主，不冒充同步）。
    static func heartOn(entryId: String) {
        Task {
            guard let song = await fetchSong(entryId: entryId) else {
                Breadcrumbs.log("store.likeplus heart library=skip")
                return
            }
            do {
                try await MusicLibrary.shared.add(song)
                Breadcrumbs.log("store.likeplus heart library=added")
            } catch {
                Breadcrumbs.log("store.likeplus heart library=failed "
                    + "error=\(error.localizedDescription)")
            }
        }
    }

    /// 加号菜单：加资料库 / 加入歌单 / 新建歌单。
    @MainActor
    static func presentPlusMenu(entryId: String, title: String,
                                from host: UIView) {
        guard let presenter = topViewController() else { return }
        let sheet = UIAlertController(
            title: title, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(
            title: "加入资料库", style: .default) { _ in
            Task {
                guard let song = await fetchSong(entryId: entryId)
                else { toast("没找到这首歌"); return }
                do {
                    try await MusicLibrary.shared.add(song)
                    Breadcrumbs.log("store.likeplus plus library=added")
                    toast("已加入资料库")
                } catch {
                    Breadcrumbs.log("store.likeplus plus library=failed "
                        + "error=\(error.localizedDescription)")
                    toast("加入资料库失败")
                }
            }
        })
        sheet.addAction(UIAlertAction(
            title: "加入歌单…", style: .default) { _ in
            Task { @MainActor in
                await presentPlaylistPicker(entryId: entryId,
                                            title: title)
            }
        })
        sheet.addAction(UIAlertAction(
            title: "新建歌单…", style: .default) { _ in
            presentCreatePlaylist(entryId: entryId)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = host
            pop.sourceRect = host.bounds
        }
        Breadcrumbs.log("store.likeplus plus menu id=\(entryId)")
        presenter.present(sheet, animated: true)
    }

    @MainActor
    private static func presentPlaylistPicker(entryId: String,
                                              title: String) async {
        guard let presenter = topViewController() else { return }
        var req = MusicLibraryRequest<Playlist>()
        req.limit = 200
        let playlists = (try? await req.response())
            .map { Array($0.items) } ?? []
        Breadcrumbs.log("store.likeplus playlists n=\(playlists.count)")
        let sheet = UIAlertController(
            title: "加入歌单", message: "只列你的资料库歌单",
            preferredStyle: .actionSheet)
        for playlist in playlists.prefix(30) {
            sheet.addAction(UIAlertAction(
                title: playlist.name, style: .default) { _ in
                Task {
                    guard let song = await fetchSong(
                        entryId: entryId) else {
                        toast("没找到这首歌"); return
                    }
                    do {
                        try await MusicLibrary.shared.add(
                            song, to: playlist)
                        Breadcrumbs.log("store.likeplus plus "
                            + "playlist=added")
                        toast("已加入「\(playlist.name)」")
                    } catch {
                        // 编辑精选歌单不可编辑（MPError 5）。
                        Breadcrumbs.log("store.likeplus plus "
                            + "playlist=failed error="
                            + error.localizedDescription)
                        toast("这个歌单不能加歌（可能是编辑精选）")
                    }
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presenter.present(sheet, animated: true)
    }

    @MainActor
    private static func presentCreatePlaylist(entryId: String) {
        guard let presenter = topViewController() else { return }
        let alert = UIAlertController(
            title: "新建歌单", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "歌单名" }
        alert.addAction(UIAlertAction(
            title: "创建并加入", style: .default) { _ in
            let name = alert.textFields?.first?.text?
                .trimmingCharacters(in: .whitespaces) ?? ""
            guard !name.isEmpty else { return }
            Task {
                let song = await fetchSong(entryId: entryId)
                do {
                    _ = try await MusicLibrary.shared.createPlaylist(
                        name: name, description: nil,
                        items: song.map { [$0] } ?? [])
                    Breadcrumbs.log("store.likeplus plus "
                        + "create=ok withSong=\(song != nil ? 1 : 0)")
                    toast("已建歌单「\(name)」")
                } catch {
                    Breadcrumbs.log("store.likeplus plus "
                        + "create=failed error="
                        + error.localizedDescription)
                    toast("建歌单失败")
                }
            }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        presenter.present(alert, animated: true)
    }

    @MainActor
    private static func toast(_ message: String) {
        NativePlaybackFailureToast.show(message: message)
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.windows.first(where: \.isKeyWindow)?
            .rootViewController
        while let presented = vc?.presentedViewController {
            vc = presented
        }
        return vc
    }
}
#endif
