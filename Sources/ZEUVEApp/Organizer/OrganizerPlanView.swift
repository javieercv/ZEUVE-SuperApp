import SwiftUI
import OrganizerModule

struct OrganizerPlanView: View {
    @EnvironmentObject private var model: OrganizerViewModel
    let plan: OrganizerPlan
    @Binding var confirmExecution: Bool
    let viewportHeight: CGFloat
    @State private var selectionGroupsExpanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let summary = model.planSummary { summaryGrid(summary) }
            groupSelection

            HStack {
                Text("Movimientos")
                    .font(.title2.bold())
                Text("\(model.selectedCount) de \(plan.operations.count) seleccionados")
                    .foregroundStyle(.zeuveSecondary)
                Spacer()
                Button("Todos") { model.selectAll() }
                Button("Ninguno") { model.selectNone() }
            }

            let unreadable = plan.ignored.filter { $0.reason == OrganizerPlanner.unreadableFolderReason }
            if !unreadable.isEmpty {
                Label(
                    unreadable.count == 1
                        ? "No se ha podido leer la carpeta «\(unreadable[0].url.lastPathComponent)». El resto puede organizarse con normalidad."
                        : "No se han podido leer \(unreadable.count) carpetas. El resto puede organizarse con normalidad; están en «Elementos omitidos».",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.zeuveOrange)
                .fixedSize(horizontal: false, vertical: true)
            }

            TextField("Buscar por nombre, destino, categoría o formato", text: $model.searchText)
                .textFieldStyle(.roundedBorder)

            if plan.operations.isEmpty {
                ContentUnavailableView(
                    "No hay archivos para organizar",
                    systemImage: "checkmark.circle",
                    description: Text("La carpeta está vacía o todos sus elementos han sido omitidos por seguridad.")
                )
                .frame(minHeight: 180)
            } else if model.filteredOperations.isEmpty {
                ContentUnavailableView.search(text: model.searchText)
                    .frame(minHeight: 180)
            } else {
                OrganizerVirtualList(
                    items: model.filteredOperations,
                    rowHeight: 56,
                    viewportHeight: viewportHeight,
                    coordinateSpace: .page,
                    framed: true
                ) { operation in
                    operationRow(operation)
                        .overlay(alignment: .bottom) { Divider() }
                }
            }

            if !plan.ignored.isEmpty {
                DisclosureGroup("Elementos omitidos (\(plan.ignored.count))") {
                    GeometryReader { viewport in
                        ScrollView {
                            OrganizerVirtualList(
                                items: plan.ignored,
                                rowHeight: 32,
                                viewportHeight: viewport.size.height,
                                coordinateSpace: .ignored
                            ) { item in
                                ignoredRow(item)
                            }
                        }
                        .coordinateSpace(name: OrganizerScrollSpace.ignored)
                    }
                    .frame(height: min(CGFloat(plan.ignored.count) * 32, 320))
                    .padding(.top, 8)
                }
            }

            HStack {
                Button("Exportar plan…") { model.exportPlan() }
                Spacer()
                Button {
                    confirmExecution = true
                } label: {
                    Label("Organizar seleccionados", systemImage: "folder.badge.checkmark")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canExecute)
            }
        }
    }

    private var groupSelection: some View {
        HStack(alignment: .top, spacing: 8) {
            DisclosureGroup("Selección por categoría y formato", isExpanded: $selectionGroupsExpanded) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(model.selectionGroups) { group in
                        let category = group.id
                        let categoryIDs = group.ids
                        VStack(alignment: .leading, spacing: 7) {
                            Toggle(isOn: groupBinding(ids: categoryIDs)) {
                                HStack {
                                    Label(category, systemImage: icon(for: category))
                                        .font(.body.weight(.semibold))
                                    Spacer()
                                    Text("\(categoryIDs.count)")
                                        .font(.caption)
                                        .foregroundStyle(.zeuveSecondary)
                                }
                            }
                            FlowLayout(spacing: 7) {
                                ForEach(group.formats) { format in
                                    Toggle(format.id, isOn: groupBinding(ids: format.ids))
                                        .toggleStyle(.button)
                                        .controlSize(.small)
                                }
                            }
                        }
                        if category != model.selectionGroups.last?.id { Divider() }
                    }
                }
                .padding(.top, 10)
            }
            ContextualHelpButton(topic: ZEUVEHelpTopics.groupSelection)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
    }

    private func summaryGrid(_ summary: OrganizerPlanSummary) -> some View {
        HStack(spacing: 12) {
            SummaryTile(title: "Archivos", value: "\(summary.files)", image: "doc.on.doc")
            SummaryTile(title: "Carpetas nuevas", value: "\(summary.foldersToCreate)", image: "folder.badge.plus")
            SummaryTile(title: "Relacionados", value: "\(summary.relatedGroups)", image: "link")
            SummaryTile(title: "Conflictos", value: "\(summary.conflicts)", image: "exclamationmark.triangle")
            SummaryTile(title: "Omitidos", value: "\(summary.ignored)", image: "minus.circle")
        }
    }

    private func operationRow(_ operation: OrganizerMoveOperation) -> some View {
        HStack(spacing: 12) {
            Toggle("Seleccionar \(operation.source.lastPathComponent)", isOn: Binding(
                get: { model.selectedIDs.contains(operation.id) },
                set: { model.setSelected([operation.id], selected: $0) }
            ))
            .labelsHidden()
            Image(systemName: icon(for: operation.category))
                .frame(width: 26)
                .foregroundStyle(operation.conflict ? Color.zeuveOrange : Color.accentColor)
            VStack(alignment: .leading, spacing: 3) {
                Text(operation.source.lastPathComponent)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(relativeDestination(operation.destination))
                    .font(.caption)
                    .foregroundStyle(.zeuveSecondary)
                    .lineLimit(1)
            }
            Spacer()
            if operation.conflict {
                Label("Renombrado", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(.zeuveOrange)
                    .lineLimit(1)
            }
            Text(operation.formatFolder)
                .font(.caption)
                .foregroundStyle(.zeuveSecondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func ignoredRow(_ item: OrganizerIgnoredItem) -> some View {
        HStack {
            Image(systemName: "minus.circle")
                .foregroundStyle(.zeuveSecondary)
            Text(item.url.lastPathComponent)
            Spacer()
            Text(item.reason)
                .font(.caption)
                .foregroundStyle(.zeuveSecondary)
        }
        .lineLimit(1)
    }

    private func groupBinding(ids: Set<UUID>) -> Binding<Bool> {
        Binding(
            get: { !ids.isEmpty && ids.isSubset(of: model.selectedIDs) },
            set: { model.setSelected(ids, selected: $0) }
        )
    }

    private func relativeDestination(_ url: URL) -> String {
        String(url.path.dropFirst(plan.baseFolder.path.count + 1))
    }

    private func icon(for category: String) -> String {
        switch category {
        case "Imágenes": return "photo"
        case "Vídeos": return "film"
        case "Audio": return "waveform"
        case "Documentos": return "doc.text"
        case "Código": return "chevron.left.forwardslash.chevron.right"
        case "Comprimidos": return "archivebox"
        case "Relacionados": return "link"
        default: return "doc"
        }
    }
}

private struct SummaryTile: View {
    let title: String
    let value: String
    let image: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: image)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.title3.bold())
                Text(title).font(.caption).foregroundStyle(.zeuveSecondary)
            }
            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
    }
}

// El espacio nombrado está en el viewport, no en el documento desplazable.
enum OrganizerScrollSpace: Hashable {
    case page
    case ignored
}

enum OrganizerVirtualization {
    static let overscan = 4

    /// Offset del viewport respecto al principio de la lista; solo incluye filas
    /// que intersectan el viewport y cuatro filas de margen a cada lado.
    static func visibleRange(
        offset: CGFloat,
        viewportHeight: CGFloat,
        rowHeight: CGFloat,
        count: Int
    ) -> Range<Int> {
        guard count > 0, offset.isFinite, viewportHeight.isFinite,
              rowHeight.isFinite, viewportHeight > 0, rowHeight > 0 else { return 0..<0 }
        let totalHeight = CGFloat(count) * rowHeight
        let end = offset + viewportHeight
        guard totalHeight.isFinite, offset < totalHeight, end > 0 else { return 0..<0 }

        // Acotar en coma flotante antes de convertir evita desbordamientos de Int,
        // incluso con offsets enormes o una altura de fila subnormal.
        let first = min(CGFloat(count), max(0, floor(offset / rowHeight)))
        let last = min(CGFloat(count), max(0, ceil(min(totalHeight, end) / rowHeight)))
        let lower = first >= CGFloat(count) ? count : Int(first)
        let upper = last >= CGFloat(count) ? count : Int(last)
        return max(0, lower - overscan)..<(upper + min(overscan, count - upper))
    }
}

private struct OrganizerVisibleRangeKey: PreferenceKey {
    static let defaultValue: Range<Int> = 0..<0

    static func reduce(value: inout Range<Int>, nextValue: () -> Range<Int>) {
        // El overlay vacío también aporta el valor por defecto. No debe borrar
        // la medida del GeometryReader; si no hay intersección, todo queda vacío.
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

/// Reserva el alto exacto sin pedir a SwiftUI que mida las filas intermedias.
/// La geometría solo publica un Range equatable: el offset no es estado de la página.
private struct OrganizerVirtualList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let rowHeight: CGFloat
    let viewportHeight: CGFloat
    let coordinateSpace: OrganizerScrollSpace
    var framed = false
    @ViewBuilder let row: (Item) -> Row
    @State private var visibleRange: Range<Int> = 0..<0

    var body: some View {
        // El filtro puede reducir los datos antes de la siguiente medida geométrica.
        let range = min(visibleRange.lowerBound, items.count)..<min(visibleRange.upperBound, items.count)
        GeometryReader { geometry in
            Color.clear.preference(
                key: OrganizerVisibleRangeKey.self,
                value: OrganizerVirtualization.visibleRange(
                    offset: -geometry.frame(in: .named(coordinateSpace)).minY,
                    viewportHeight: viewportHeight,
                    rowHeight: rowHeight,
                    count: items.count
                )
            )
        }
        .frame(height: CGFloat(items.count) * rowHeight)
        .overlay(alignment: .top) {
            if !range.isEmpty {
                let shape = UnevenRoundedRectangle(
                    topLeadingRadius: framed && range.lowerBound == 0 ? 12 : 0,
                    bottomLeadingRadius: framed && range.upperBound == items.count ? 12 : 0,
                    bottomTrailingRadius: framed && range.upperBound == items.count ? 12 : 0,
                    topTrailingRadius: framed && range.lowerBound == 0 ? 12 : 0
                )
                VStack(spacing: 0) {
                    ForEach(items[range]) { item in
                        row(item)
                            .frame(height: rowHeight)
                    }
                }
                // Fondo, clip y borde del tramo visible + margen, nunca del alto total.
                .background {
                    if framed { shape.fill(.background) }
                }
                .clipShape(shape)
                .overlay {
                    if framed { shape.stroke(.quaternary).allowsHitTesting(false) }
                }
                .offset(y: CGFloat(range.lowerBound) * rowHeight)
            }
        }
        .onPreferenceChange(OrganizerVisibleRangeKey.self) { range in
            if visibleRange != range { visibleRange = range }
        }
    }
}
