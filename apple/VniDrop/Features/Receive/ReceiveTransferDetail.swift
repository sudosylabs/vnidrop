import Foundation

extension Array where Element == TransferFileModel {
	/// A shared folder already names the transfer, so the rows drop it.
	var withoutSharedFolder: [TransferFileModel] {
		guard let folder = first?.name.split(separator: "/", maxSplits: 1).first,
			  allSatisfy({ $0.name.hasPrefix(folder + "/") })
		else { return self }
		return map { TransferFileModel(name: String($0.name.dropFirst(folder.count + 1)), size: $0.size) }
	}
}
