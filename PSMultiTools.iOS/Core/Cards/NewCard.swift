import Foundation

/// The content of a new, formatted card.
final class NewCard {
    private let hasEcc: Bool
    private let time: Date
    private let clusters: Int
    private let fatClusters: Int
    private let firstIndirect = CardImage.clustersPerBlock
    private let indirectClusters: Int
    private let firstFat: Int
    private let firstData: Int
    private let blocks: Int
    private let spareBlock: Int
    private let dataEnd: Int
    let stride: Int
    let pageCount: Int

    /// Size of the file.
    var size: Int { pageCount * stride }

    /// The pages of the superblock, the allocation table and the root folder. All others have the value of erased memory.
    let usedPages: [Int]

    /// - Parameters:
    ///   - megabytes: 8, 16, 32 or 64. Games are only made for 8 MB.
    ///   - hasEcc: True for PCSX2 and the PS3, false for Open PS2 Loader.
    ///   - time: Time of the root folder.
    init(megabytes: Int, hasEcc: Bool, time: Date) {
        self.hasEcc = hasEcc
        self.time = time
        clusters = megabytes * 1024
        fatClusters = (clusters * 4 - 1) / CardImage.clusterSize + 1
        indirectClusters = (fatClusters * 4 - 1) / CardImage.clusterSize + 1
        firstFat = firstIndirect + indirectClusters
        firstData = firstFat + fatClusters
        blocks = clusters / CardImage.clustersPerBlock
        spareBlock = blocks - 2
        dataEnd = spareBlock * CardImage.clustersPerBlock - firstData
        stride = CardPages.strideOf(hasEcc)
        pageCount = clusters * CardImage.pagesPerCluster
        usedPages = [0] + (firstIndirect * CardImage.pagesPerCluster..<(firstData + 1) * CardImage.pagesPerCluster)
    }

    /// The content of a used page.
    func page(_ number: Int) -> [UInt8] {
        var data = [UInt8](repeating: CardImage.erased, count: stride)
        let cluster = number / CardImage.pagesPerCluster
        if number == 0 {
            writeSuperblock(&data)
        } else if cluster < firstFat {
            writeNumbers(&data, number - firstIndirect * CardImage.pagesPerCluster) { $0 < fatClusters ? firstFat + $0 : -1 }
        } else if cluster < firstData {
            writeNumbers(&data, number - firstFat * CardImage.pagesPerCluster) { $0 >= 1 && $0 < dataEnd ? CardImage.freeCluster : CardImage.lastCluster }
        } else if number % CardImage.pagesPerCluster == 0 {
            CardImage.writeEntry(&data, ".", CardImage.newFolder, 2, 0, 0, time)
        } else {
            CardImage.writeEntry(&data, "..", CardImage.rootParent, 0, 0, 0, time)
        }
        if hasEcc { CardEcc.updateUnlessErased(&data, 0) }
        return data
    }

    /// Writes the numbers of one page of a table.
    private func writeNumbers(_ data: inout [UInt8], _ page: Int, _ value: (Int) -> Int) {
        for i in 0..<CardImage.numbersPerPage { data.putI32le(i * 4, value(page * CardImage.numbersPerPage + i)) }
    }

    /// The values from 340 on are working data that the console writes too.
    private func writeSuperblock(_ data: inout [UInt8]) {
        for i in 0..<384 { data[i] = 0 }
        data.put(0, CardImage.magic.latin1)
        data.put(28, "1.2.0.0".latin1)
        data.putU16le(40, CardImage.pageSize)
        data.putU16le(42, CardImage.pagesPerCluster)
        data.putU16le(44, CardImage.pagesPerBlock)
        data.putU16le(46, 0xFF00)
        for (i, number) in [clusters, firstData, dataEnd, 0, blocks - 1, spareBlock].enumerated() { data.putI32le(48 + i * 4, number) }
        for i in 0..<indirectClusters { data.putI32le(80 + i * 4, firstIndirect + i) }
        for i in 208..<336 { data[i] = CardImage.erased }
        data[336] = 2
        data[337] = 0x2B
        let working = [CardImage.clusterSize, CardImage.clusterSize / 4, CardImage.clustersPerBlock, -1, 0, 0, 0, clusters / 1000 * 1000 + 1, 0, 0, -1]
        for (i, number) in working.enumerated() { data.putI32le(340 + i * 4, number) }
    }

    /// Writes the complete image.
    func writeTo(_ output: ByteOutput, _ operation: Operation) throws {
        let used = Set(usedPages)
        let erased = [UInt8](repeating: CardImage.erased, count: stride)
        for number in 0..<pageCount {
            if number % 1024 == 0 { try operation.report(number * stride, pageCount * stride) }
            try output.write(used.contains(number) ? page(number) : erased)
        }
    }
}
