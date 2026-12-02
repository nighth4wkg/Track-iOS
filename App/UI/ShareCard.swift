import SwiftUI
import TrackCore

/// A picture to share (a rank card, a month's recap), the PWA's ShareCard.tsx: a 360-wide card in the app's own tokens,
/// drawn at 3 pixels a point, so what the sheet shows is the file itself.
enum ShareShape: Hashable { case story, square }

/// The picture's sizes (the PWA's CARD): its width and the two heights, the pixels a point, the story's big word, and
/// the accent's wash from the top (its width and height as parts of the card's, where it fades out, how strong).
enum ShareSize {
    static let width: CGFloat = 360, story: CGFloat = 640, scale: CGFloat = 3
    static let hero: CGFloat = 56, heroLine: CGFloat = 60
    static let glowWide: CGFloat = 1.2, glowTall: CGFloat = 0.55, glowEnd: CGFloat = 0.7, glowStrength = 0.22
    static func height(_ shape: ShareShape) -> CGFloat { shape == .story ? story : width }
}

/// One part of the picture, top to bottom: its height and how it looks. A list that can `fit` more is its least here
/// and, given the height the others leave, keeps as many rows as fit. A `foot` sits at the bottom.
struct CardBlock {
    var height: CGFloat
    var view: AnyView
    var fit: ((CGFloat) -> CardBlock)?
    var foot = false

    private static var pad: CGFloat { Space.s6 }
    private static var inner: CGFloat { ShareSize.width - 2 * pad }
    private static func line(_ text: String, _ style: TextStyle, _ color: Color, weight: Font.Weight? = nil) -> some View {
        Text(text).font(.system(size: style.size, weight: weight ?? style.weight)).foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(Shrink.figure).frame(height: style.lineHeight)
    }

    /// The headline: the rank icon on its own, a small label, the big word in its colour and a line under it; down the
    /// middle (a story) or beside the icon (`side`, a square).
    static func hero(emblem: Color? = nil, label: String, word: String, color: Color, detail: String? = nil, plain: Bool = false, side: Bool = false) -> CardBlock {
        let detailStyle: TextStyle = plain ? .t16 : .t14, detailColor = plain ? Palette.text : Palette.muted
        let icon = emblem.map { Icon.rank.image(IconSize.emblem).foregroundStyle($0).frame(width: Size.emblem, height: Size.emblem) }
        if side {
            let lines = TextStyle.t14.lineHeight + TextStyle.t28.lineHeight + (detail == nil ? 0 : TextStyle.t14.lineHeight)
            return CardBlock(height: max(emblem == nil ? 0 : Size.emblem, lines), view: AnyView(HStack(spacing: Space.s4) {
                icon
                VStack(alignment: .leading, spacing: 0) {
                    line(label, .t14, Palette.muted)
                    line(word, .t28, color)
                    if let detail { line(detail, detailStyle, detailColor) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }))
        }
        var heights = [TextStyle.t14.lineHeight, ShareSize.heroLine] + (detail == nil ? [] : [detailStyle.lineHeight])
        if emblem != nil { heights.insert(Size.emblem + Space.s2, at: 0) }
        return CardBlock(height: Space.s4 + heights.reduce(0, +) + CGFloat(heights.count - 1) * Space.s1, view: AnyView(VStack(spacing: Space.s1) {
            if let icon { icon.padding(.bottom, Space.s2) }
            line(label, .t14, Palette.muted)
            Text(word).font(.system(size: ShareSize.hero, weight: .bold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(Shrink.figure).frame(height: ShareSize.heroLine)
            if let detail { line(detail, detailStyle, detailColor) }
        }
        .padding(.top, Space.s4)))
    }

    /// The rank ladder: a bar a rank, full up to the one reached and part of it, the names under them (a story).
    static func ladder(_ names: [String], _ colors: [Color], rank: Int, part: Double, labels: Bool) -> CardBlock {
        CardBlock(height: Size.bar + (labels ? Space.s2 + TextStyle.t12.lineHeight : 0), view: AnyView(HStack(spacing: Space.s1) {
            ForEach(names.indices, id: \.self) { index in
                VStack(spacing: Space.s2) {
                    Bar(value: index < rank ? 1 : index == rank ? (part * 100).rounded(.down) / 100 : 0, color: colors[index])
                    if labels { line(names[index], .t12, index == rank ? colors[index] : Palette.muted) }
                }
            }
        }))
    }

    /// One bar across, and a line under it in the middle.
    static func progress(_ value: Double, _ color: Color, _ text: String) -> CardBlock {
        CardBlock(height: Size.bar + Space.s2 + TextStyle.t14.lineHeight, view: AnyView(VStack(spacing: Space.s2) {
            Bar(value: value, color: color)
            line(text, .t14, Palette.muted)
        }))
    }

    /// Lines of text down the left, each in its own size and colour.
    static func lines(_ lines: [(String, TextStyle, Color)]) -> CardBlock {
        CardBlock(height: lines.reduce(0) { $0 + $1.1.lineHeight }, view: AnyView(VStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { index in line(lines[index].0, lines[index].1, lines[index].2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)))
    }

    /// A card of rows, a line between each: a name (and a smaller line under it) on the left, its value on the right, or
    /// a change from one value to another. Without `keep`, it shows as many whole rows, from the first, as fit.
    struct Row { var name: String; var detail: String?; var value: String; var color: Color; var from: (value: String, color: Color)?
        var height: CGFloat { 2 * Space.s2 + TextStyle.t16.lineHeight + (detail == nil ? 0 : TextStyle.t12.lineHeight) }
    }
    static func rows(_ all: [Row], keep: Int? = nil) -> CardBlock {
        let rows = Array(all.prefix(keep ?? 0))
        return CardBlock(height: rows.reduce(0) { $0 + $1.height }, view: AnyView(VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                let row = rows[index]
                HStack(spacing: Space.s3) {
                    VStack(alignment: .leading, spacing: 0) {
                        line(row.name, .t16, Palette.text)
                        if let detail = row.detail { line(detail, .t12, Palette.muted) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let from = row.from {
                        line(from.value, .t14, from.color, weight: .semibold)
                        Icon.next.image(IconSize.small).foregroundStyle(Palette.muted)
                    }
                    line(row.value, .t14, row.color, weight: .semibold).frame(maxWidth: inner / 2, alignment: .trailing).fixedSize()
                }
                .padding(.horizontal, Space.s4)
                .frame(height: row.height)
                .overlay(alignment: .top) { if index > 0 { Palette.line.frame(height: Size.hairline) } }
            }
        }
        .raised()), fit: keep != nil || !rows.isEmpty ? nil : { room in
            var kept = 0, used: CGFloat = 0
            while kept < all.count, used + all[kept].height <= room { used += all[kept].height; kept += 1 }
            return Self.rows(all, keep: kept)
        })
    }

    /// Tiles two to a row: a small label over a number and its unit.
    static func tiles(_ tiles: [(label: String, value: String, unit: String?)]) -> CardBlock {
        let tall = 2 * Space.s3 + TextStyle.t12.lineHeight + Space.s1 + TextStyle.t20.lineHeight, rows = CGFloat((tiles.count + 1) / 2)
        return CardBlock(height: rows * tall + (rows - 1) * Space.s3, view: AnyView(LazyVGrid(columns: Array(repeating: GridItem(spacing: Space.s3), count: 2), spacing: Space.s3) {
            ForEach(tiles.indices, id: \.self) { index in
                let tile = tiles[index]
                VStack(alignment: .leading, spacing: Space.s1) {
                    line(tile.label, .t12, Palette.muted)
                    HStack(alignment: .firstTextBaseline, spacing: Space.s1) {
                        line(tile.value, .t20, Palette.text)
                        if let unit = tile.unit { line(unit, .t14, Palette.muted) }
                    }
                }
                .padding(Space.s3)
                .frame(maxWidth: .infinity, minHeight: tall, maxHeight: tall, alignment: .leading)
                .raised()
            }
        }))
    }

    /// A card with one stand-out set: a small label, the set (with a badge beside it), and a line under it.
    static func best(_ label: String, _ value: String, badge: String?, _ detail: String) -> CardBlock {
        let row = max(TextStyle.t20.lineHeight, TextStyle.t12.lineHeight + 2 * Pad.badge)
        return CardBlock(height: 2 * Space.s4 + TextStyle.t12.lineHeight + Space.s1 + row + TextStyle.t14.lineHeight, view: AnyView(VStack(alignment: .leading, spacing: 0) {
            line(label, .t12, Palette.muted).padding(.bottom, Space.s1)
            HStack(spacing: Space.s2) { line(value, .t20, Palette.text); if let badge { Badge(text: badge) } }.frame(height: row)
            line(detail, .t14, Palette.muted)
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .raised()))
    }

    /// A card of two facts side by side, each a coloured label, a set and a line under it; one alone sits in the middle.
    static func stats(_ stats: [(label: String, color: Color, value: String, detail: String)]) -> CardBlock {
        CardBlock(height: 2 * Space.s4 + TextStyle.t12.lineHeight + TextStyle.t16.lineHeight + TextStyle.t12.lineHeight + 2 * Space.s2, view: AnyView(HStack(alignment: .top, spacing: Space.s3) {
            ForEach(stats.indices, id: \.self) { index in
                let stat = stats[index]
                VStack(alignment: stats.count == 1 ? .center : .leading, spacing: Space.s2) {
                    line(stat.label, .t12, stat.color)
                    line(stat.value, .t16, Palette.text)
                    line(stat.detail, .t12, Palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: stats.count == 1 ? .center : .leading)
            }
        }
        .padding(Space.s4)
        .raised()))
    }

    /// A small line at the bottom of the picture.
    static func foot(_ text: String) -> CardBlock {
        CardBlock(height: TextStyle.t12.lineHeight, view: AnyView(line(text, .t12, Palette.muted)), foot: true)
    }

    /// The picture: the app's name and the stamp across from it, then the parts, a list keeping as many rows as fit and a
    /// picture that still overflows drawn smaller; the room left goes into the gaps alike, so no empty band opens up.
    static func picture(_ shape: ShareShape, stamp: String, accent: Color, _ parts: [CardBlock]) -> some View {
        let brandHeight = max(IconSize.logo, TextStyle.t16.lineHeight), height = ShareSize.height(shape)
        let brand = CardBlock(height: brandHeight, view: AnyView(HStack(spacing: Space.s2) {
            TrackMark(size: IconSize.logo)
            line("track", .t16, Palette.text)
            Spacer(minLength: Space.s3)
            line(stamp, .t14, Palette.muted)
        }))
        let sum = { (list: [CardBlock]) in 2 * pad + list.reduce(0) { $0 + $1.height } + CGFloat(list.count - 1) * Space.s3 }
        let least = [brand] + parts
        let blocks = least.map { $0.fit?(height - sum(least)) ?? $0 }
        let scale = min(1, height / sum(blocks)), tall = height / scale, wide = ShareSize.width / scale
        let spread = max(0, tall - sum(blocks)) / CGFloat(max(1, blocks.count - 1))
        var tops: [CGFloat] = [], y = pad
        for block in blocks {
            if block.foot { y = max(y, tall - pad - block.height) }
            tops.append(y)
            y += block.height + Space.s3 + spread
        }
        return ZStack(alignment: .topLeading) {
            Palette.background
            EllipticalGradient(colors: [accent, .clear], endRadiusFraction: ShareSize.glowEnd)
                .frame(width: 2 * wide * ShareSize.glowWide, height: 2 * tall * ShareSize.glowTall)
                .position(x: wide / 2, y: 0)
                .opacity(ShareSize.glowStrength)
            ForEach(blocks.indices, id: \.self) { index in
                blocks[index].view.frame(width: wide - 2 * pad, height: blocks[index].height).offset(x: pad, y: tops[index])
            }
        }
        .frame(width: wide, height: tall)
        .clipped()
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: ShareSize.width, height: height, alignment: .topLeading)
        .environment(\.dynamicTypeSize, .large)
    }
}

/// The share sheet (the PWA's ShareSheet): Story or Square, the picture, anything else to choose, then Share and Save image.
struct ShareSheet<More: View>: View {
    @Environment(AppModel.self) private var model
    let title: String
    let subtitle: String
    var stamp = Date.now.formatted(.gregorian.month(.abbreviated).day().year())
    let build: (ShareShape) -> (accent: Color, blocks: [CardBlock])
    @ViewBuilder var more: More
    @State private var shape = ShareShape.story

    var body: some View {
        let image = render(shape)
        SheetFrame(title: title, subtitle: subtitle, pinned: AnyView(
            Seg(label: "Shape", options: [(value: ShareShape.story, text: "Story"), (value: .square, text: "Square")], value: $shape).padding(.top, Space.s3))) {
            Group {
                if let image { Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: Radius.card)) }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Space.s3)
            .accessibilityElement().accessibilityLabel("\(title), as a picture")
            more
            if let image {
                ShareLink(item: Image(uiImage: image), preview: SharePreview(title, image: Image(uiImage: image))) {
                    Label { Text("Share") } icon: { Icon.upload.image(IconSize.small) }
                }
                .buttonStyle(PrimaryStyle())
                .padding(.top, Space.s3)
                Button("Save image") {
                    UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                    model.show("Picture saved")
                }
                .buttonStyle(SecondaryStyle())
                .padding(.top, Space.s3)
            }
        }
    }

    private func render(_ shape: ShareShape) -> UIImage? {
        let card = build(shape)
        let renderer = ImageRenderer(content: CardBlock.picture(shape, stamp: stamp, accent: card.accent, card.blocks))
        renderer.scale = ShareSize.scale
        return renderer.uiImage
    }
}

extension ShareSheet where More == EmptyView {
    init(title: String, subtitle: String, stamp: String, build: @escaping (ShareShape) -> (accent: Color, blocks: [CardBlock])) {
        self.init(title: title, subtitle: subtitle, stamp: stamp, build: build) { EmptyView() }
    }
}
