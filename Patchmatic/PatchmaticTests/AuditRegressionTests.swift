import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Patchmatic

@MainActor
@Suite(.serialized)
struct AuditRegressionTests {
    @Test func rackDiscardAfterTwoEditsRestoresPatchData() {
        let f = SampleFixture()
        let vm = RackViewModel(document: f.document)
        vm.removeModuleFromRack(f.placed(named: "VCF").id)
        vm.addCase()
        vm.discardEditing()
        #expect(f.rackCase.placedModules.count == 3)
        #expect(f.patch.cables.count == 2)
        #expect(f.patch.knobValues.count == 4)
    }

    @Test func autosaveAdjustmentAfterTwoRackEditsKeepsCommittedPatch() throws {
        let f = SampleFixture()
        let vm = RackViewModel(document: f.document)
        vm.removeModuleFromRack(f.placed(named: "VCF").id)
        vm.addCase()
        let copy = try JSONDecoder().decode(PatchmaticDocument.self, from: encode(f.document))
        vm.restoreCommittedState(in: copy)
        #expect(copy.patches[0].cables.count == 2)
    }

    @Test func discardRestoresTheEditedPatchAfterSelectionChanges() {
        let f = SampleFixture()
        let other = Patch(name: "Other", rackID: f.rack.id)
        f.document.patches.append(other)
        let vm = PatchViewModel(document: f.document)
        vm.updatePatchNotes("Uncommitted A")
        f.document.activePatchID = other.id
        vm.discardEditing()
        #expect(f.patch.patchNotes.isEmpty)
        #expect(other.name == "Other")
        #expect(other.cables.isEmpty)
    }

    @Test func addingPatchWhileEditingWaitsForConfirmation() {
        let f = SampleFixture()
        let vm = PatchViewModel(document: f.document)
        let count = f.document.patches.count
        vm.updatePatchNotes("Uncommitted A")
        vm.addPatch(rackID: f.rack.id)
        #expect(f.document.patches.count == count)
        #expect(vm.pendingNewPatchRackID == f.rack.id)
        vm.confirmSelectionChange(save: false)
        let newPatch = f.document.patches.last!
        #expect(f.document.patches.count == count + 1)
        #expect(f.document.activePatchID == newPatch.id)
        #expect(f.patch.patchNotes.isEmpty)
        #expect(newPatch.cables.isEmpty)
        #expect(vm.pendingNewPatchRackID == nil)
    }

    @Test func cancellingAddPatchWhileEditingKeepsTheEdits() {
        let f = SampleFixture()
        let vm = PatchViewModel(document: f.document)
        let count = f.document.patches.count
        vm.updatePatchNotes("Uncommitted A")
        vm.addPatch(rackID: f.rack.id)
        vm.cancelSelectionChange()
        #expect(f.document.patches.count == count)
        #expect(f.patch.patchNotes == "Uncommitted A")
        #expect(vm.isEditing)
        #expect(vm.pendingNewPatchRackID == nil)
    }

    @Test func addingRackWhileEditingKeepsLaterEditsInASession() {
        let f = SampleFixture()
        let vm = RackViewModel(document: f.document)
        let count = f.document.racks.count
        vm.addCase()
        vm.addRack()
        #expect(f.document.racks.count == count)
        vm.confirmSelectionChange(save: false)
        let newRack = f.document.racks.last!
        #expect(f.document.activeRackID == newRack.id)
        #expect(f.rack.cases.count == 1)
        vm.addCase()
        vm.discardEditing()
        #expect(newRack.cases.count == 1)
    }

    @Test func duplicatingRackWhileEditingCopiesTheCommittedRack() {
        let f = SampleFixture()
        let vm = RackViewModel(document: f.document)
        vm.addCase()
        vm.duplicateRack(f.rack)
        vm.confirmSelectionChange(save: false)
        let copy = f.document.racks.last!
        #expect(copy.id != f.rack.id)
        #expect(copy.cases.count == 1)
    }

    @Test func cancellingAddRackWhileEditingKeepsTheEdits() {
        let f = SampleFixture()
        let vm = RackViewModel(document: f.document)
        let count = f.document.racks.count
        vm.addCase()
        vm.addRack()
        vm.cancelSelectionChange()
        #expect(f.document.racks.count == count)
        #expect(f.rack.cases.count == 2)
        #expect(vm.isEditing)
    }

    @Test func addingModuleWhileEditingWaitsForConfirmation() {
        let f = SampleFixture()
        let vm = ModuleEditorViewModel(document: f.document)
        let module = f.definition(named: "VCO")
        let name = module.name, count = f.document.moduleLibrary.count
        vm.selectedModuleIDs = [module.id]
        vm.prepareEdit()
        module.name = "Uncommitted"
        vm.addModule()
        #expect(f.document.moduleLibrary.count == count)
        vm.confirmSelectionChange(save: false)
        #expect(f.document.moduleLibrary.first { $0.id == module.id }?.name == name)
        #expect(f.document.moduleLibrary.count == count + 1)
        #expect(vm.selectedModuleIDs == [f.document.moduleLibrary.last!.id])
    }

    @Test func duplicatingModuleWhileEditingCopiesTheCommittedModule() {
        let f = SampleFixture()
        let vm = ModuleEditorViewModel(document: f.document)
        let module = f.definition(named: "VCO")
        let controlCount = module.controls.count
        vm.selectedModuleIDs = [module.id]
        vm.prepareEdit()
        module.controls.removeAll()
        vm.duplicateModule(module)
        vm.confirmSelectionChange(save: false)
        let copy = f.document.moduleLibrary.last!
        #expect(copy.id != module.id)
        #expect(copy.controls.count == controlCount)
    }

    @Test func importingImageWhileEditingOffersDetectionOnlyAfterCreation() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let oldDir = ImageStore.imagesDir
        ImageStore.setImagesDirectory(dir)
        defer { ImageStore.setImagesDirectory(oldDir); try? FileManager.default.removeItem(at: dir) }
        let f = SampleFixture()
        let vm = ModuleEditorViewModel(document: f.document)
        let module = f.definition(named: "VCO")
        let count = f.document.moduleLibrary.count
        vm.selectedModuleIDs = [module.id]
        vm.prepareEdit()
        module.name = "Uncommitted"
        vm.importImage(image(.red))
        #expect(f.document.moduleLibrary.count == count)
        #expect(!vm.offerControlDetection)
        vm.confirmSelectionChange(save: true)
        #expect(f.document.moduleLibrary.count == count + 1)
        #expect(vm.selectedModuleIDs == [f.document.moduleLibrary.last!.id])
        #expect(vm.offerControlDetection)
    }

    private func image(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 20, height: 20), flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
    }

    /// Runs `body` with module images stored in a temporary directory.
    private func withTemporaryImages(_ body: (URL) throws -> Void) rethrows {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let oldDir = ImageStore.imagesDir
        ImageStore.setImagesDirectory(dir)
        defer { ImageStore.setImagesDirectory(oldDir); try? FileManager.default.removeItem(at: dir) }
        try body(dir)
    }

    @Test func replacingOriginalBackgroundPreservesDuplicateImage() throws {
        try withTemporaryImages { dir in
            let f = SampleFixture()
            let vm = ModuleEditorViewModel(document: f.document)
            let original = f.definition(named: "VCO")
            vm.selectedModuleIDs = [original.id]
            vm.setBackgroundImage(image(.red))
            vm.commitEditing()
            let filename = try #require(original.imageFileName)
            let before = try Data(contentsOf: dir.appendingPathComponent(filename))
            vm.duplicateModule(original)
            let copy = try #require(vm.selectedModule)
            vm.selectedModuleIDs = [original.id]
            vm.setBackgroundImage(image(.blue))
            #expect(vm.isEditing)
            vm.commitEditing()
            #expect(copy.imageFileName == filename)
            let after = try Data(contentsOf: dir.appendingPathComponent(filename))
            #expect(after == before)
            #expect(original.imageFileName != filename)
        }
    }

    @Test func undoingBackgroundReplacementRestoresTheOldImage() throws {
        try withTemporaryImages { dir in
            let f = SampleFixture()
            let vm = ModuleEditorViewModel(document: f.document), undo = makeUndoManager()
            vm.undoManager = undo
            let module = f.definition(named: "VCO")
            vm.selectedModuleIDs = [module.id]
            vm.setBackgroundImage(image(.red))
            vm.commitEditing()
            let old = try #require(module.imageFileName)
            vm.setBackgroundImage(image(.blue))
            let new = try #require(module.imageFileName)
            undo.undo()
            #expect(module.imageFileName == old)
            vm.commitEditing()
            #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(old).path))
            #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(new).path))
        }
    }

    @Test func discardingBackgroundReplacementRemovesTheNewImage() throws {
        try withTemporaryImages { dir in
            let f = SampleFixture()
            let vm = ModuleEditorViewModel(document: f.document)
            let module = f.definition(named: "VCO")
            vm.selectedModuleIDs = [module.id]
            vm.setBackgroundImage(image(.red))
            vm.commitEditing()
            let old = try #require(module.imageFileName)
            vm.setBackgroundImage(image(.blue))
            let new = try #require(module.imageFileName)
            vm.discardEditing()
            let restored = try #require(f.document.moduleLibrary.first { $0.id == module.id })
            #expect(restored.imageFileName == old)
            #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(old).path))
            #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(new).path))
        }
    }

    @Test func committingBackgroundReplacementRemovesTheUnusedOldImage() throws {
        try withTemporaryImages { dir in
            let f = SampleFixture()
            let vm = ModuleEditorViewModel(document: f.document)
            let module = f.definition(named: "VCO")
            vm.selectedModuleIDs = [module.id]
            vm.setBackgroundImage(image(.red))
            vm.commitEditing()
            let old = try #require(module.imageFileName)
            vm.setBackgroundImage(image(.blue))
            #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(old).path))
            vm.commitEditing()
            #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(old).path))
            #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(module.imageFileName!).path))
        }
    }

    @Test func syncMigrationCopiesUpdatedMediaOverStaleDestination() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = dir.appendingPathComponent("source")
        let destination = dir.appendingPathComponent("destination")
        let destImages = SyncFolder.imagesDir(in: destination)
        let oldImages = ImageStore.imagesDir, oldAudio = AudioStore.audioDir
        let bookmark = UserDefaults.standard.object(forKey: AppSettings.syncFolderBookmark)
        let readOnly = ImageStore.isReadOnly
        try FileManager.default.createDirectory(at: destImages, withIntermediateDirectories: true)
        ImageStore.setImagesDirectory(source)
        AudioStore.setAudioDirectory(source)
        defer {
            ImageStore.setImagesDirectory(oldImages); AudioStore.setAudioDirectory(oldAudio)
            ImageStore.isReadOnly = readOnly
            UserDefaults.standard.set(bookmark, forKey: AppSettings.syncFolderBookmark)
            try? FileManager.default.removeItem(at: dir)
        }
        let name = "same-module.jpg"
        try Data("new image".utf8).write(to: source.appendingPathComponent(name))
        try Data("old image".utf8).write(to: destImages.appendingPathComponent(name))
        let module = ModuleDefinition(imageFileName: name)
        let manager = DocumentManager(document: PatchmaticDocument(moduleLibrary: [module]))
        try manager.moveLibrary(to: destination)
        #expect(try Data(contentsOf: destImages.appendingPathComponent(name)) == Data("new image".utf8))
    }

    /// Runs `body` with media stored in `source` and a sync folder `destination`,
    /// restoring storage settings afterwards.
    private func withMigrationFolders(_ body: (_ source: URL, _ destination: URL) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = dir.appendingPathComponent("source")
        let destination = dir.appendingPathComponent("destination")
        let oldImages = ImageStore.imagesDir, oldAudio = AudioStore.audioDir
        let bookmark = UserDefaults.standard.object(forKey: AppSettings.syncFolderBookmark)
        let readOnly = ImageStore.isReadOnly
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        ImageStore.setImagesDirectory(source)
        AudioStore.setAudioDirectory(source)
        defer {
            ImageStore.setImagesDirectory(oldImages); AudioStore.setAudioDirectory(oldAudio)
            ImageStore.isReadOnly = readOnly
            UserDefaults.standard.set(bookmark, forKey: AppSettings.syncFolderBookmark)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: source.path)
            try? FileManager.default.removeItem(at: dir)
        }
        try body(source, destination)
    }

    @Test func syncMigrationReportsUnreadableSourceFolder() throws {
        try withMigrationFolders { source, destination in
            try Data("image".utf8).write(to: source.appendingPathComponent("a.jpg"))
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: source.path)
            let manager = DocumentManager(document: PatchmaticDocument(moduleLibrary: [ModuleDefinition(imageFileName: "a.jpg")]))
            #expect(throws: (any Error).self) { try manager.moveLibrary(to: destination) }
            #expect(!FileManager.default.fileExists(atPath: SyncFolder.documentURL(in: destination).path))
        }
    }

    @Test func syncMigrationStopsWhenReferencedMediaIsNotLocal() throws {
        try withMigrationFolders { source, destination in
            try Data().write(to: source.appendingPathComponent(".a.jpg.icloud"))
            let manager = DocumentManager(document: PatchmaticDocument(moduleLibrary: [ModuleDefinition(imageFileName: "a.jpg")]))
            #expect(throws: DocumentManager.DocumentError.self) { try manager.moveLibrary(to: destination) }
            #expect(!FileManager.default.fileExists(atPath: SyncFolder.documentURL(in: destination).path))
        }
    }

    @Test func syncMigrationAllowsMediaAlreadyMissingFromTheSource() throws {
        try withMigrationFolders { _, destination in
            let manager = DocumentManager(document: PatchmaticDocument(moduleLibrary: [ModuleDefinition(imageFileName: "gone.jpg")]))
            try manager.moveLibrary(to: destination)
            #expect(FileManager.default.fileExists(atPath: SyncFolder.documentURL(in: destination).path))
        }
    }

    @Test func pinDroppedOnACaseMovesWithTheCase() throws {
        let f = SampleFixture()
        let rackVM = RackViewModel(document: f.document)
        let vm = PatchViewModel(document: f.document)
        vm.rackVM = rackVM
        let frame = rackVM.caseContentFrame(f.rackCase)
        let point = CGPoint(x: frame.midX, y: frame.midY)
        let cableID = f.patch.cables[0].id
        vm.addCablePin(cableID: cableID, pin: vm.makeCablePin(at: point, sortIndex: 0))
        let pin = try #require(f.patch.cables[0].pins.first)
        #expect(pin.caseID == f.rackCase.id)
        #expect(GeometryHelpers.pinWorldPosition(pin, rack: f.rack) == point)
        f.rackCase.positionX += 100
        let moved = GeometryHelpers.pinWorldPosition(f.patch.cables[0].pins[0], rack: f.rack)
        #expect(moved == CGPoint(x: point.x + 100, y: point.y))
    }

    @Test func pinDraggedOffACaseIsDetached() throws {
        let f = SampleFixture()
        let rackVM = RackViewModel(document: f.document)
        let vm = PatchViewModel(document: f.document)
        vm.rackVM = rackVM
        let frame = rackVM.caseContentFrame(f.rackCase)
        let cableID = f.patch.cables[0].id
        vm.addCablePin(cableID: cableID, pin: vm.makeCablePin(at: CGPoint(x: frame.midX, y: frame.midY), sortIndex: 0))
        let pinID = try #require(f.patch.cables[0].pins.first).id
        let outside = CGPoint(x: frame.minX - 500, y: frame.minY - 500)
        vm.moveCablePin(cableID: cableID, pinID: pinID, to: outside, caseID: vm.caseID(at: outside))
        let pin = f.patch.cables[0].pins[0]
        #expect(pin.caseID == nil)
        #expect(GeometryHelpers.pinWorldPosition(pin, rack: f.rack) == outside)
        let inside = CGPoint(x: frame.minX + 10, y: frame.minY + 10)
        vm.moveCablePin(cableID: cableID, pinID: pinID, to: inside, caseID: vm.caseID(at: inside))
        #expect(f.patch.cables[0].pins[0].caseID == f.rackCase.id)
    }

    @Test func deletingModuleDefinitionPurgesItsPatchReferences() {
        let f = SampleFixture()
        let vm = ModuleEditorViewModel(document: f.document)
        vm.deleteModules([f.definition(named: "VCF").id])
        #expect(f.rackCase.placedModules.count == 2)
        #expect(f.patch.cables.isEmpty)
        #expect(f.patch.knobValues.count == 2)
        #expect(f.patch.patchPointOrder.isEmpty)
    }

    @Test func loadingRemovesPatchDataForMissingModules() throws {
        let f = SampleFixture()
        let vcf = f.placed(named: "VCF").id
        f.rackCase.placedModules.removeAll { $0.id == vcf }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try encode(f.document).write(to: url)
        let manager = DocumentManager(document: PatchmaticDocument())
        try manager.load(from: url)
        let patch = try #require(manager.document.patches.first)
        #expect(patch.cables.isEmpty)
        #expect(patch.knobValues.count == 2)
        #expect(patch.patchPointOrder.isEmpty)
    }

    @Test func removingCurrentSetEntryUpdatesCanvasSelection() {
        let f = SampleFixture()
        let second = Patch(name: "Second", rackID: f.rack.id)
        f.document.patches.append(second)
        let vm = PatchSetViewModel(document: f.document)
        vm.addSet()
        vm.addPatchToSet(f.patch)
        vm.addPatchToSet(second)
        vm.goTo(index: 0)
        vm.removePatchFromSet(at: 0)
        #expect(vm.currentPatch?.id == second.id)
        #expect(f.document.activePatchID == second.id)
    }

    @Test func removingLastSetEntryShowsTheNewLastEntry() {
        let f = SampleFixture()
        let second = Patch(name: "Second", rackID: f.rack.id)
        f.document.patches.append(second)
        let vm = PatchSetViewModel(document: f.document)
        vm.addSet()
        vm.addPatchToSet(f.patch)
        vm.addPatchToSet(second)
        vm.goTo(index: 1)
        vm.removePatchFromSet(at: 1)
        #expect(vm.currentPatch?.id == f.patch.id)
        #expect(f.document.activePatchID == f.patch.id)
    }

    @Test func addingFirstPatchToEmptySetShowsIt() {
        let f = SampleFixture()
        let other = Patch(name: "Other", rackID: f.rack.id)
        f.document.patches.append(other)
        let vm = PatchSetViewModel(document: f.document)
        vm.addSet()
        vm.addPatchToSet(other)
        #expect(vm.currentPatch?.id == other.id)
        #expect(f.document.activePatchID == other.id)
    }

    @Test func deletingActiveSetShowsTheNextSetsPatch() {
        let f = SampleFixture()
        let other = Patch(name: "Other", rackID: f.rack.id)
        f.document.patches.append(other)
        let vm = PatchSetViewModel(document: f.document)
        vm.addSet()
        vm.addPatchToSet(other)
        let remaining = vm.activeSet!
        vm.addSet()
        vm.addPatchToSet(f.patch)
        vm.requestDeleteSet(vm.activeSet!)
        vm.confirmDeleteSet()
        #expect(f.document.activeSetID == remaining.id)
        #expect(vm.currentPatch?.id == other.id)
        #expect(f.document.activePatchID == other.id)
    }

    @Test func cancelledCableDragStopsItsSimulation() {
        let f = SampleFixture()
        let rackVM = RackViewModel(document: f.document)
        let vm = PatchViewModel(document: f.document)
        vm.rackVM = rackVM
        let c = f.patch.cables[0]
        vm.beginDrag(moduleID: c.fromModuleID, controlID: c.fromControlID, point: CGPoint(x: 70, y: 170))
        let overlay = PatchCableOverlay(rackVM: rackVM, patchVM: vm, cableHover: CableHoverState())
        overlay.startDragRope()
        #expect(vm.cableSimulator.hasActiveRopes)
        vm.endDrag(moduleID: nil, controlID: nil)
        for _ in 0..<600 { vm.cableSimulator.step(dt: 1.0 / 60.0) }
        #expect(!vm.cableSimulator.hasActiveRopes)
        vm.cableSimulator.removeAll()
    }

    @Test func completedCableDragKeepsItsRopeForTheNewCable() {
        let f = SampleFixture()
        let rackVM = RackViewModel(document: f.document)
        let vm = PatchViewModel(document: f.document)
        vm.rackVM = rackVM
        let c = f.patch.cables[0]
        vm.beginDrag(moduleID: c.fromModuleID, controlID: c.fromControlID, point: CGPoint(x: 70, y: 170))
        let overlay = PatchCableOverlay(rackVM: rackVM, patchVM: vm, cableHover: CableHoverState())
        overlay.startDragRope()
        vm.endDrag(moduleID: c.toModuleID, controlID: c.toControlID)
        #expect(vm.cableSimulator.pointsForRope(id: PatchViewModel.dragRopeID) != nil)
        vm.cableSimulator.removeAll()
    }

    @Test func keyboardNudgeHasAnUndoStep() {
        let f = SampleFixture()
        let vm = ModuleEditorViewModel(document: f.document), undo = makeUndoManager()
        let module = f.definition(named: "VCO")
        vm.selectedModuleIDs = [module.id]
        vm.selectedControlIDs = [module.controls[0].id]
        vm.undoManager = undo
        let before = module.controls[0].position.x
        vm.moveSelectedControls(dx: 0.005, dy: 0)
        #expect(undo.canUndo)
        undo.undo()
        #expect(module.controls[0].position.x == before)
    }

    @Test func keyboardNudgeAfterAnotherEditUndoesOnlyTheNudge() {
        let f = SampleFixture()
        let vm = ModuleEditorViewModel(document: f.document), undo = makeUndoManager()
        let module = f.definition(named: "VCO")
        vm.selectedModuleIDs = [module.id]
        vm.selectedControlIDs = [module.controls[0].id]
        vm.undoManager = undo
        vm.setSelectedControlsSize(.large)
        let before = module.controls[0].position.x
        vm.moveSelectedControls(dx: 0.005, dy: 0)
        undo.undo()
        #expect(module.controls[0].position.x == before)
        #expect(module.controls[0].size == .large)
    }

    @Test(arguments: [1, -1])
    func adjacentSelectedModulesNudgeTogether(delta: Int) {
        let definition = ModuleDefinition(widthHP: 8)
        let a = PlacedModule(moduleDefinitionID: definition.id, rowIndex: 0, positionInRow: 10)
        let b = PlacedModule(moduleDefinitionID: definition.id, rowIndex: 0, positionInRow: 18)
        let rackCase = Case(rows: [RackRow()], rowWidthHP: 84, placedModules: [a, b])
        let rack = Rack(cases: [rackCase])
        let doc = PatchmaticDocument(moduleLibrary: [definition], racks: [rack], activeRackID: rack.id)
        let vm = RackViewModel(document: doc)
        vm.selectedPlacedModuleIDs = [a.id, b.id]
        vm.nudgeSelectedModules(by: delta)
        #expect(rackCase.placedModules[0].positionInRow == 10 + delta)
        #expect(rackCase.placedModules[1].positionInRow == 18 + delta)
    }

    @Test func blockedNudgeMovesNothingAndHasNoUndoStep() {
        let definition = ModuleDefinition(widthHP: 8)
        let a = PlacedModule(moduleDefinitionID: definition.id, rowIndex: 0, positionInRow: 10)
        let b = PlacedModule(moduleDefinitionID: definition.id, rowIndex: 0, positionInRow: 18)
        let blocker = PlacedModule(moduleDefinitionID: definition.id, rowIndex: 0, positionInRow: 26)
        let rackCase = Case(rows: [RackRow()], rowWidthHP: 84, placedModules: [a, b, blocker])
        let rack = Rack(cases: [rackCase])
        let doc = PatchmaticDocument(moduleLibrary: [definition], racks: [rack], activeRackID: rack.id)
        let vm = RackViewModel(document: doc), undo = makeUndoManager()
        vm.undoManager = undo
        vm.selectedPlacedModuleIDs = [a.id, b.id]
        vm.nudgeSelectedModules(by: 1)
        #expect(rackCase.placedModules[0].positionInRow == 10)
        #expect(rackCase.placedModules[1].positionInRow == 18)
        #expect(!undo.canUndo)
        #expect(!vm.isEditing)
    }

    @Test func printedLabelsIgnoreTheCanvasLabelsToggle() throws {
        let f = SampleFixture()
        let rackVM = RackViewModel(document: f.document)
        let patchVM = PatchViewModel(document: f.document)
        patchVM.rackVM = rackVM
        func render() throws -> Data {
            let view = PatchPrintView(rack: f.rack, patch: f.patch, rackVM: rackVM, patchVM: patchVM,
                                      isDarkMode: false, showPatchNumbers: false)
            let image = try #require(ImageRenderer(content: view).cgImage)
            return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        }
        rackVM.showLabels = true
        let withLabels = try render()
        rackVM.showLabels = false
        let withoutLabels = try render()
        #expect(withLabels == withoutLabels)
    }

    @Test func cancellingAddModuleWhileEditingKeepsTheEdits() {
        let f = SampleFixture()
        let vm = ModuleEditorViewModel(document: f.document)
        let module = f.definition(named: "VCO")
        let count = f.document.moduleLibrary.count
        vm.selectedModuleIDs = [module.id]
        vm.prepareEdit()
        module.name = "Uncommitted"
        vm.addModule()
        vm.cancelSelectionChange()
        #expect(f.document.moduleLibrary.count == count)
        #expect(module.name == "Uncommitted")
        #expect(vm.isEditing)
    }

    @Test func undoMediaRemovalThenCommitPreservesRestoredFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let oldImages = ImageStore.imagesDir, oldAudio = AudioStore.audioDir
        ImageStore.setImagesDirectory(dir)
        AudioStore.setAudioDirectory(dir)
        defer {
            ImageStore.setImagesDirectory(oldImages)
            AudioStore.setAudioDirectory(oldAudio)
            try? FileManager.default.removeItem(at: dir)
        }
        try Data([1,2,3]).write(to: dir.appendingPathComponent("screen.jpg"))
        try Data([1,2,3]).write(to: dir.appendingPathComponent("audio.m4a"))
        let f = SampleFixture()
        let moduleID = f.placed(named: "VCO").id, controlID = UUID()
        f.patch.addScreenImageFile(forModule: moduleID, control: controlID, filename: "screen.jpg")
        f.patch.audioPreviewFilename = "audio.m4a"
        let vm = PatchViewModel(document: f.document), undo = makeUndoManager()
        vm.undoManager = undo
        vm.removeScreenImageFile(moduleID: moduleID, controlID: controlID, at: 0)
        vm.removeAudioPreview()
        undo.undo()
        undo.undo()
        #expect(f.patch.audioPreviewFilename == "audio.m4a")
        #expect(f.patch.screenImages[0].activeFilename == "screen.jpg")
        vm.commitEditing()
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("screen.jpg").path))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("audio.m4a").path))
    }
}
