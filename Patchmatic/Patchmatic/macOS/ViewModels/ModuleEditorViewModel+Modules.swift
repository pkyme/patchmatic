import SwiftUI

extension ModuleEditorViewModel {
    // MARK: - Module CRUD

    func setModuleFormat(_ module: ModuleDefinition, to newFormat: RowSize) {
        guard newFormat != module.format else { return }
        prepareEdit()
        let scale = newFormat.heightMM / module.format.heightMM
        let newHP = Int((CGFloat(module.widthHP) * scale).rounded())
        module.format = newFormat
        module.widthHP = max(EurorackConstants.minModuleHP, min(EurorackConstants.maxModuleHP, newHP))
    }

    func setModuleWidthHP(_ module: ModuleDefinition, to widthHP: Int) {
        prepareEdit()
        module.widthHP = widthHP
    }

    /// Adds a module and selects it. While editing, asks to save or discard the edits first.
    func addModule() {
        requestModuleCreation(.add)
    }

    /// Duplicates a module and selects the copy. While editing, asks to save or discard the
    /// edits first, so the copy is made from the committed module.
    func duplicateModule(_ module: ModuleDefinition) {
        requestModuleCreation(.duplicate(moduleID: module.id))
    }

    /// Creates a module from an image and selects it. While editing, asks to save or
    /// discard the edits first.
    func importImage(_ image: PlatformImage) {
        requestModuleCreation(.importImage(image))
    }

    func requestModuleCreation(_ creation: ModuleCreation) {
        if isEditing {
            pendingModuleCreation = creation
        } else {
            performModuleCreation(creation)
        }
    }

    func performModuleCreation(_ creation: ModuleCreation) {
        switch creation {
        case .add:
            createModule()
        case .duplicate(let moduleID):
            if let module = document.moduleLibrary.first(where: { $0.id == moduleID }) { createDuplicate(of: module) }
        case .importImage(let image):
            createModule(from: image)
        }
    }

    func createModule() {
        let name = GeometryHelpers.uniqueName("New Module", among: document.moduleLibrary.map(\.name))
        let module = ModuleDefinition(name: name)
        document.moduleLibrary.append(module)
        selectedModuleIDs = [module.id]
    }

    func renameModule(_ module: ModuleDefinition, to newName: String) {
        let others = document.moduleLibrary.filter { $0.id != module.id }.map(\.name)
        module.name = GeometryHelpers.uniqueName(newName, among: others)
    }

    func requestDeleteModule(_ module: ModuleDefinition) {
        requestDeleteModules([module.id])
    }

    func requestDeleteSelectedModules() {
        requestDeleteModules(selectedModuleIDs)
    }

    func requestDeleteModules(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        if ids.contains(where: document.isModuleInUse) {
            pendingDeleteModuleIDs = ids
        } else {
            deleteModules(ids)
        }
    }

    func confirmDeleteModules() {
        guard let ids = pendingDeleteModuleIDs else { return }
        pendingDeleteModuleIDs = nil
        deleteModules(ids)
    }

    func deleteModules(_ ids: Set<UUID>) {
        // Uncommitted edits to a deleted module have nothing left to apply to
        if let data = editSession.snapshot,
           let edited = restoreFromSnapshot(data, as: ModuleDefinition.self),
           ids.contains(edited.id) {
            editSession.discardEditing()
        }
        for id in ids {
            if let module = document.moduleLibrary.first(where: { $0.id == id }) {
                if let filename = module.imageFileName {
                    deleteImageIfUnused(filename, excludingModuleID: module.id)
                }
                document.moduleLibrary.removeAll { $0.id == module.id }
                // Patches lose their cables, values, notes, screen images and group memberships for
                // the removed placements. Screen image files are left on disk.
                for rack in document.racks {
                    var removedIDs = Set<UUID>()
                    for rackCase in rack.cases {
                        removedIDs.formUnion(rackCase.placedModules.filter { $0.moduleDefinitionID == module.id }.map(\.id))
                        rackCase.placedModules.removeAll { $0.moduleDefinitionID == module.id }
                    }
                    guard !removedIDs.isEmpty else { continue }
                    for patch in document.patches where patch.rackID == rack.id {
                        patch.removeReferences(toModules: removedIDs)
                    }
                }
                selectedModuleIDs.remove(module.id)
            }
        }
        if selectedModuleIDs.isEmpty {
            backgroundImage = nil
        }
    }

    func createDuplicate(of module: ModuleDefinition) {
        let copyName = GeometryHelpers.uniqueName("\(module.name) Copy", among: document.moduleLibrary.map(\.name))
        let copy = ModuleDefinition(
            name: copyName,
            format: module.format,
            widthHP: module.widthHP,
            controls: module.controls.map { var c = $0; c.id = UUID(); return c },
            imageFileName: module.imageFileName
        )
        document.moduleLibrary.append(copy)
        selectedModuleIDs = [copy.id]
    }
    // MARK: - Image Import

    func createModule(from image: PlatformImage) {
        let geometry = ImageAnalyzer.analyzeGeometry(image)
        let importName = GeometryHelpers.uniqueName("Imported Module", among: document.moduleLibrary.map(\.name))
        let module = ModuleDefinition(
            name: importName,
            format: geometry.suggestedFormat,
            widthHP: geometry.suggestedWidthHP,
            controls: []
        )
        let filename = ImageStore.makeFilename(for: module.id)
        if ImageStore.save(image, filename: filename) {
            module.imageFileName = filename
        }
        document.moduleLibrary.append(module)
        selectedModuleIDs = [module.id]
        backgroundImage = image
        offerControlDetection = true
    }

    /// Replaces the selected module's background as an undoable edit. The old and new files
    /// both stay on disk until the session ends, then whichever is unused is deleted.
    func setBackgroundImage(_ image: PlatformImage) {
        guard let module = selectedModule else { return }
        let filename = ImageStore.makeFilename(for: module.id)
        guard ImageStore.save(image, filename: filename) else { return }
        prepareEdit()
        if let oldFilename = module.imageFileName { imageCleanupCandidates.insert(oldFilename) }
        imageCleanupCandidates.insert(filename)
        module.imageFileName = filename
        backgroundImage = image
    }

    /// Background of the module being edited as last committed, which discard restores
    var committedImageFilename: String? {
        editSession.snapshot
            .flatMap { restoreFromSnapshot($0, as: ModuleDefinition.self) }?
            .imageFileName
    }

    /// Deletes images replaced during the session that nothing references any more.
    func removeUnusedImages() {
        var used = Set(document.moduleLibrary.compactMap(\.imageFileName))
        if let committed = committedImageFilename { used.insert(committed) }
        for filename in imageCleanupCandidates where !used.contains(filename) { ImageStore.delete(filename) }
        imageCleanupCandidates = []
    }

    func deleteImageIfUnused(_ filename: String, excludingModuleID: UUID) {
        let stillUsed = document.moduleLibrary.contains { $0.id != excludingModuleID && $0.imageFileName == filename }
            || committedImageFilename == filename
        if !stillUsed { ImageStore.delete(filename) }
    }
}
