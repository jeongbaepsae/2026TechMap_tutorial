/*
Abstract:
The SharePlay activity for playing Yacht Dice together.
*/
import CoreTransferable
import GroupActivities
import UIKit

struct YachtDiceActivity: GroupActivity, Transferable {
    var metadata: GroupActivityMetadata {
        var metadata = GroupActivityMetadata()
        metadata.title = "LEGEND DICE"
        metadata.type = .generic
        metadata.previewImage = UIImage(named: "SharePlayIcon")?.cgImage
        return metadata
    }

    // Lets a ShareLink start the activity from the system share sheet.
    static var transferRepresentation: some TransferRepresentation {
        GroupActivityTransferRepresentation { _ in YachtDiceActivity() }
    }
}
