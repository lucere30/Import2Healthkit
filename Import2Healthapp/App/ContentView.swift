import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var model: ImportViewModel
    @State private var showPicker = false
    @State private var confirmImport = false

    var body: some View {
        NavigationStack {
            Form {
                environmentSection
                fileSection
                if model.phase == .scanning { scanningSection }
                if let scan = model.scan, model.phase == .scanned || model.phase == .finished {
                    overviewSection(scan)
                    selectionSection
                    optionsSection
                    startSection
                }
                if model.phase == .importing { importingSection }
                if model.phase == .finished { resultSection }
                if let e = model.errorText {
                    Section("错误") { Text(e).foregroundStyle(.red).textSelection(.enabled) }
                }
                helpSection
            }
            .navigationTitle("Import2Healthapp")
            .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let u = urls.first { model.pickedFolder(u) }
            }
            .alert("确认导入", isPresented: $confirmImport) {
                Button("开始", role: .destructive) { model.startImport() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("数据会写入当前登录的 Apple ID 的“健康”。来源会显示为“Import2Healthapp”。\n\n导入过程中请保持本 App 在前台、不要锁屏。\n\n如需撤销：健康 App > 右上角头像 > App > Import2Healthapp > 删除所有数据。")
            }
            .onAppear { if model.entitlementOK == nil { model.checkEntitlement() } }
        }
    }

    // MARK: - 各个分区

    private var environmentSection: some View {
        Section("1. 环境检查") {
            HStack {
                Image(systemName: model.entitlementOK == true ? "checkmark.circle.fill" :
                        (model.entitlementOK == false ? "xmark.octagon.fill" : "hourglass"))
                    .foregroundStyle(model.entitlementOK == true ? Color.green : (model.entitlementOK == false ? Color.red : Color.secondary))
                Text(model.entitlementMessage).font(.callout)
            }
        }
    }

    private var fileSection: some View {
        Section {
            Button("选择解压后的导出文件夹…") { showPicker = true }
                .disabled(model.phase == .scanning || model.phase == .importing)
            if let msg = model.folderMessage { Text(msg).font(.callout) }
            if model.xmlURL != nil && (model.phase == .idle || model.phase == .finished) {
                Button("扫描文件") { model.startScan() }
            }
        } header: {
            Text("2. 导出文件")
        } footer: {
            Text("先在“文件”App 里点一下 导出.zip 解压，得到 apple_health_export 文件夹，再在这里选中它。建议把文件夹放在“我的 iPhone”里，而不是 iCloud 云盘。")
        }
    }

    private var scanningSection: some View {
        Section("正在扫描") {
            ProgressView(value: model.scanFraction)
            Text(model.scanStatus).font(.footnote).foregroundStyle(.secondary)
            Text("已读取 \(Int(model.scanFraction * 100))%，发现 \(model.scanUnits) 条记录").font(.callout)
            Button("取消", role: .destructive) { model.cancel() }
        }
    }

    private func overviewSection(_ scan: ScanResult) -> some View {
        Section("3. 文件概况") {
            LabeledContent("记录总数", value: "\(scan.totalUnits)")
            LabeledContent("体能训练", value: "\(scan.workouts.count)（路线 \(scan.routeCount)）")
            if let a = scan.minDate, let b = scan.maxDate {
                LabeledContent("时间范围", value: "\(a.formatted(date: .numeric, time: .omitted)) – \(b.formatted(date: .numeric, time: .omitted))")
            }
            ForEach(scan.otherCounts.sorted(by: { $0.key < $1.key }), id: \.key) { item in
                Text("\(Mappings.otherElementNames[item.key] ?? item.key)：\(item.value) 条，不会导入")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var selectionSection: some View {
        Section {
            NavigationLink {
                SourcesView()
            } label: {
                LabeledContent("数据来源", value: "\(model.sources.filter(\.selected).count)/\(model.sources.count)")
            }
            NavigationLink {
                TypesView()
            } label: {
                LabeledContent("数据类型", value: "\(model.types.filter(\.selected).count)/\(model.types.count)")
            }
            Toggle("只导入此日期之后", isOn: $model.useFromDate)
            if model.useFromDate { DatePicker("开始日期", selection: $model.fromDate, displayedComponents: .date) }
            Toggle("只导入此日期之前", isOn: $model.useToDate)
            if model.useToDate { DatePicker("结束日期", selection: $model.toDate, displayedComponents: .date) }
        } header: {
            Text("4. 选择要导入的内容")
        } footer: {
            Text("导入另一个 Apple ID 的数据时：如果两个账号在同一时期用的是同一块手表/同一台手机，那段时间的数据当前账号里已经有了，请用日期范围或来源排除，否则会出现重复。")
        }
    }

    private var optionsSection: some View {
        Section {
            Toggle("多来源累计数据去重", isOn: $model.dedupeCumulative)
            Toggle("训练期间的明细挂到训练上", isOn: $model.associateWithWorkouts)
            Toggle("导入运动路线（GPS）", isOn: $model.importRoutes)
            if let u = model.resumeAvailableUnit, let total = model.scan?.totalUnits {
                Toggle("从上次中断处继续（已完成 \(u)/\(total)）", isOn: $model.useResume)
                if model.useResume && !model.resumeMatchesOptions {
                    Text("当前选项与上次不同，将从头开始导入。").font(.footnote).foregroundStyle(.orange)
                }
                Button("清除续传记录", role: .destructive) { model.clearResume() }
            }
        } header: {
            Text("5. 选项")
        } footer: {
            Text("去重：导入后所有数据都来自同一个来源（本 App），“健康”无法再按来源优先级去重，所以 iPhone 和手表同时记录的步数/距离/能量会被重复计算。开启后，按“数据来源”页里的优先级，低优先级来源与高优先级来源重叠的部分会被扣除。")
        }
    }

    private var startSection: some View {
        Section {
            if model.importSucceeded {
                Text("本文件已经成功导入过。再次导入同样的范围可能产生重复数据；如需重来，请先在“健康”里删除“Import2Healthapp”的全部数据。")
                    .font(.footnote).foregroundStyle(.orange)
            }
            Button {
                confirmImport = true
            } label: {
                Text("开始导入").frame(maxWidth: .infinity).bold()
            }
            .disabled(model.entitlementOK != true || model.types.allSatisfy { !$0.selected } || model.sources.allSatisfy { !$0.selected })
        }
    }

    private var importingSection: some View {
        Section("正在导入") {
            let p = model.progress
            ProgressView(value: p.unitsTotal > 0 ? Double(p.unitsDone) / Double(p.unitsTotal) : 0)
            Text("\(p.unitsDone) / \(p.unitsTotal)").font(.callout.monospacedDigit())
            Text("已写入 \(p.saved)　跳过 \(p.skipped)　失败 \(p.failed)").font(.callout.monospacedDigit())
            Text("训练 \(p.workoutsSaved)　路线 \(p.routesSaved)").font(.callout.monospacedDigit())
            Text(p.status).font(.footnote).foregroundStyle(.secondary)
            Button("暂停 / 取消（可稍后继续）", role: .destructive) { model.cancel() }
        }
    }

    private var resultSection: some View {
        Section("结果") {
            if let s = model.summary {
                Text(s).font(.callout).textSelection(.enabled)
            }
            if let url = model.logURL {
                ShareLink("分享日志文件", item: url)
            }
        }
    }

    private var helpSection: some View {
        Section("说明") {
            Text("• 活动圆环汇总、锻炼分钟数、站立小时、心电图、个人资料等，Apple 不允许第三方 App 写入。\n• 导入的数据来源统一显示为“Import2Healthapp”，原始来源名称保存在每条记录的元数据（I2HOriginalSource）里。\n• 日志保存在“文件”App > 我的 iPhone > Import2Healthapp。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct SourcesView: View {
    @EnvironmentObject var model: ImportViewModel

    var body: some View {
        List {
            Section {
                ForEach($model.sources) { $row in
                    Toggle(isOn: $row.selected) {
                        VStack(alignment: .leading) {
                            Text(row.name)
                            Text("\(row.count) 条").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onMove { from, to in model.sources.move(fromOffsets: from, toOffset: to) }
            } footer: {
                Text("点右上角“编辑”可拖动排序：越靠上优先级越高（用于步数、距离、能量等累计数据的去重）。")
            }
        }
        .navigationTitle("数据来源")
        .toolbar { EditButton() }
    }
}

struct TypesView: View {
    @EnvironmentObject var model: ImportViewModel

    var body: some View {
        List {
            Section {
                Button("全选（可写入的）") {
                    for i in model.types.indices where !model.types[i].readOnly { model.types[i].selected = true }
                }
                Button("全不选") {
                    for i in model.types.indices { model.types[i].selected = false }
                }
            }
            Section {
                ForEach($model.types) { $row in
                    Toggle(isOn: $row.selected) {
                        VStack(alignment: .leading) {
                            Text(Mappings.displayName(row.identifier))
                            Text("\(row.count) 条" + (row.readOnly ? " · 不支持写入" : ""))
                                .font(.caption).foregroundStyle(row.readOnly ? Color.orange : Color.secondary)
                        }
                    }
                    .disabled(row.readOnly)
                }
            }
        }
        .navigationTitle("数据类型")
    }
}
