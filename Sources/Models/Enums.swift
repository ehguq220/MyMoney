import Foundation
import FoundationModels

enum AccountType: String, Codable, Sendable, CaseIterable, Identifiable {
    case cash
    case debit
    case credit
    case bank

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cash: return "현금"
        case .debit: return "체크카드"
        case .credit: return "신용카드"
        case .bank: return "은행 계좌"
        }
    }

    var sfSymbol: String {
        switch self {
        case .cash: return "banknote"
        case .debit: return "creditcard"
        case .credit: return "creditcard.fill"
        case .bank: return "building.columns.fill"
        }
    }
}

@Generable
enum TransactionType: String, Codable, Sendable, CaseIterable, Identifiable {
    case expense
    case income
    case transfer
    case refund

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .expense: return "지출"
        case .income: return "수입"
        case .transfer: return "이체"
        case .refund: return "환불/취소"
        }
    }
}

enum TransactionSource: String, Codable, Sendable, CaseIterable, Identifiable {
    case applePay
    case notification
    case manual

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .applePay: return "Apple Pay"
        case .notification: return "알림 자동분석"
        case .manual: return "직접 입력"
        }
    }
}

enum ShortcutLogSource: String, Codable, Sendable, CaseIterable, Identifiable {
    case applePay
    case notification

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .applePay: return "Apple Pay"
        case .notification: return "알림"
        }
    }
}

enum ShortcutLogStatus: String, Codable, Sendable, CaseIterable, Identifiable {
    case saved
    case merged
    case filtered
    case failed

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .saved: return "저장됨"
        case .merged: return "병합됨"
        case .filtered: return "필터됨"
        case .failed: return "실패"
        }
    }
}

enum RecurringCycle: String, Codable, Sendable, CaseIterable, Identifiable {
    case monthly
    case yearly

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .monthly: return "매월"
        case .yearly: return "매년"
        }
    }
}
