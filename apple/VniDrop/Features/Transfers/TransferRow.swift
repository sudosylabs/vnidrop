extension TransferStatus {
	/// Still preparing, sharing or receiving: listed under Now.
	var isActive: Bool {
		switch self {
		case .importing, .sharing, .receiving: return true
		case .done, .failed, .cancelled, .stopped: return false
		}
	}
}
