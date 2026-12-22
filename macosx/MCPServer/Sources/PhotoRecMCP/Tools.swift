import Foundation
import MCP

func property(_ type: String, _ description: String) -> Value {
    ["type": .string(type), "description": .string(description)]
}

func schema(_ properties: [String: Value] = [:], required: [String] = []) -> Value {
    [
        "type": "object",
        "properties": .object(properties),
        "required": .array(required.map { .string($0) }),
    ]
}

let source = property("string", "Absolute path of a disk image or device, such as /dev/disk4.")
let partition = property("integer", "Partition number from find_partitions.")
private let destination = property("string", "Existing folder to write into, on a different disk than the source.")
private let includeDeleted = property("boolean", "Include deleted entries. Default true.")

extension [String: Value] {
    func string(_ key: String) throws -> String {
        guard let value = self[key]?.stringValue else { throw ToolError("Missing string argument: \(key)") }
        return value
    }

    func int(_ key: String) throws -> Int {
        guard let value = self[key]?.intValue else { throw ToolError("Missing integer argument: \(key)") }
        return value
    }
}

private func result(_ value: Value) throws -> CallTool.Result {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return .text(String(decoding: try encoder.encode(value), as: UTF8.self))
}

func registerTools(on server: Server, engine: RecoveryEngine, allowWrites: Bool) async {
    func add(
        _ name: String, _ description: String, _ input: Value, _ annotations: Tool.Annotations,
        _ body: @escaping @Sendable ([String: Value]) async throws -> Value
    ) async {
        let tool = Tool(name: name, description: description, inputSchema: input, annotations: annotations)
        await server.addTool(tool) { arguments, _ in try result(try await body(arguments)) }
    }

    let readOnly: Tool.Annotations = [.readOnly, .openWorld(false)]
    let writesFiles: Tool.Annotations = [.readOnly(false), .destructive(false), .openWorld(false)]

    await add("list_disks", "List the physical disks this process can read.", schema(), readOnly) { _ in
        try await engine.listDisks()
    }

    await add(
        "list_recovery_targets",
        "List the regions of a source that recover_files can scan: the whole disk and each partition. These target numbers differ from find_partitions numbers.",
        schema(["source": source], required: ["source"]), readOnly
    ) { try await engine.listRecoveryTargets(source: $0.string("source")) }

    await add("list_file_types", "List the file types recover_files can carve.", schema(), readOnly) { _ in
        await engine.listFileTypes()
    }

    await add(
        "recover_files",
        "Start carving files out of a recovery target with PhotoRec, into recup_dir.N folders in the destination. Runs in the background.",
        schema(
            [
                "source": source,
                "destination": destination,
                "target": property("integer", "Target number from list_recovery_targets. Optional if there is only one."),
                "file_types": [
                    "type": "array", "items": ["type": "string"],
                    "description": "Extensions from list_file_types, such as jpg. Default: PhotoRec's defaults.",
                ],
                "free_space_only": property("boolean", "Scan only unallocated space. Default false."),
            ], required: ["source", "destination"]),
        writesFiles
    ) { arguments in
        try await engine.startRecovery(
            source: arguments.string("source"),
            destination: arguments.string("destination"),
            target: arguments["target"]?.intValue,
            fileTypes: arguments["file_types"]?.arrayValue?.compactMap(\.stringValue),
            freeSpaceOnly: arguments["free_space_only"]?.boolValue ?? false)
    }

    await add(
        "continue_recovery", "Resume a paused recovery into another folder.",
        schema(["destination": destination], required: ["destination"]), writesFiles
    ) { try await engine.continueRecovery(destination: $0.string("destination")) }

    await add(
        "find_partitions",
        "Find partitions with TestDisk. 'table' reads the partition table; 'quick' and 'deep' search for lost partitions in the background. The numbers returned are the ones the other partition tools use. On a damaged disk the detected table_type can be wrong: check it, and pass table_type before writing.",
        schema(
            [
                "source": source,
                "mode": ["type": "string", "enum": ["table", "quick", "deep"], "description": "Default table."],
                "table_type": [
                    "type": "string", "enum": .array(TableType.allCases.map { .string($0.rawValue) }),
                    "description": "Partition table type to assume. Default: detected.",
                ],
            ], required: ["source"]),
        readOnly
    ) {
        let type = $0["table_type"]?.stringValue
        if let type, TableType(rawValue: type) == nil { throw ToolError("Unknown table_type.") }
        return try await engine.findPartitions(
            source: $0.string("source"), mode: $0["mode"]?.stringValue ?? "table",
            type: type.flatMap(TableType.init))
    }

    await add(
        "list_files", "List a directory of a FAT, exFAT, NTFS or ext partition, including deleted files.",
        schema(
            [
                "source": source, "partition": partition,
                "path": property("string", "Directory, such as /DCIM. Default /."),
                "include_deleted": includeDeleted,
                "offset": property("integer", "Entries to skip. Default 0."),
                "limit": property("integer", "Entries to return, at most 1000. Default 200."),
            ], required: ["source", "partition"]),
        readOnly
    ) {
        try await engine.listFiles(
            source: $0.string("source"), partition: $0.int("partition"),
            path: $0["path"]?.stringValue ?? "/",
            includeDeleted: $0["include_deleted"]?.boolValue ?? true,
            offset: $0["offset"]?.intValue ?? 0, limit: $0["limit"]?.intValue ?? 200)
    }

    await add(
        "copy_files", "Copy a file or directory off a partition. Existing files in the destination may be overwritten.",
        schema(
            [
                "source": source, "partition": partition,
                "path": property("string", "File or directory to copy; / copies everything."),
                "destination": destination,
                "include_deleted": includeDeleted,
            ], required: ["source", "partition", "path", "destination"]),
        [.readOnly(false), .destructive(true), .openWorld(false)]
    ) {
        try await engine.copyFiles(
            source: $0.string("source"), partition: $0.int("partition"), path: $0.string("path"),
            destination: $0.string("destination"),
            includeDeleted: $0["include_deleted"]?.boolValue ?? true)
    }

    await add(
        "job_status", "Report the background recovery or partition search.",
        schema(["wait_seconds": property("integer", "Wait up to this long (max 60) for the job to end.")]),
        readOnly
    ) { try await engine.waitForJob(seconds: $0["wait_seconds"]?.intValue ?? 0) }

    await add(
        "stop_job", "Stop the background recovery or partition search.", schema(),
        [.readOnly(false), .destructive(false), .idempotent(true), .openWorld(false)]
    ) { _ in try await engine.stopJob() }

    await add(
        "create_image",
        "Copy a whole source, or one partition, into an image file on a different disk. Runs in the background.",
        schema(
            [
                "source": source,
                "destination": property("string", "Absolute path of the image file to create."),
                "partition": property("integer", "Partition number from find_partitions. Default: the whole source."),
                "overwrite": property("boolean", "Replace the file if it exists. Default false."),
            ], required: ["source", "destination"]),
        [.readOnly(false), .destructive(true), .openWorld(false)]
    ) {
        try await engine.createImage(
            source: $0.string("source"), destination: $0.string("destination"),
            partition: $0["partition"]?.intValue, overwrite: $0["overwrite"]?.boolValue ?? false)
    }

    await add(
        "inspect_boot", "Check a partition's boot sector without changing it.",
        schema(["source": source, "partition": partition], required: ["source", "partition"]), readOnly
    ) { try await engine.inspectBoot(source: $0.string("source"), partition: $0.int("partition")) }

    if allowWrites {
        await registerWriteTools(add: add, engine: engine)
    }
}

private typealias Body = @Sendable ([String: Value]) async throws -> Value

private func registerWriteTools(
    add: (String, String, Value, Tool.Annotations, @escaping Body) async -> Void, engine: RecoveryEngine
) async {
    let destructive: Tool.Annotations = [.readOnly(false), .destructive(true), .openWorld(false)]
    let confirm = property(
        "string",
        "Leave out to preview. To write, repeat the source path here, after the user has approved the preview.")
    let preview = "Writes to the source and cannot be undone. Without confirm it only previews."

    await add(
        "repair_boot", "Repair a partition's boot sector or filesystem structures. \(preview)",
        schema(
            [
                "source": source, "partition": partition,
                "action": [
                    "type": "string",
                    "enum": .array(BootAction.allCases.map { .string($0.rawValue) }),
                ],
                "confirm": confirm,
            ], required: ["source", "partition", "action"]),
        destructive
    ) {
        guard let action = BootAction(rawValue: try $0.string("action")) else {
            throw ToolError("Unknown action.")
        }
        return try await engine.repairBoot(
            source: $0.string("source"), partition: $0.int("partition"), action: action,
            confirm: $0["confirm"]?.stringValue)
    }

    await add(
        "write_partition_table",
        "Write the partitions last returned by find_partitions, leaving out deleted ones. \(preview)",
        schema(
            [
                "source": source,
                "changes": [
                    "type": "array", "description": "Status changes to apply before writing.",
                    "items": [
                        "type": "object",
                        "properties": [
                            "partition": ["type": "integer"],
                            "status": [
                                "type": "string",
                                "enum": .array(PartitionStatus.allCases.map { .string($0.rawValue) }),
                            ],
                        ],
                        "required": ["partition", "status"],
                    ],
                ],
                "confirm": confirm,
            ], required: ["source"]),
        destructive
    ) { arguments in
        var changes: [Int: PartitionStatus] = [:]
        for change in arguments["changes"]?.arrayValue ?? [] {
            guard let object = change.objectValue, let number = object["partition"]?.intValue,
                let status = object["status"]?.stringValue.flatMap(PartitionStatus.init)
            else { throw ToolError("Each change needs partition and a valid status.") }
            changes[number] = status
        }
        return try await engine.writePartitionTable(
            source: arguments.string("source"), changes: changes, confirm: arguments["confirm"]?.stringValue)
    }

    await add(
        "write_mbr_code", "Write new Intel MBR boot code. \(preview)",
        schema(["source": source, "confirm": confirm], required: ["source"]), destructive
    ) { try await engine.writeMBRCode(source: $0.string("source"), confirm: $0["confirm"]?.stringValue) }

    await add(
        "delete_partition_table", "Clear the partition table. \(preview)",
        schema(["source": source, "confirm": confirm], required: ["source"]), destructive
    ) { try await engine.deletePartitionTable(source: $0.string("source"), confirm: $0["confirm"]?.stringValue) }
}
