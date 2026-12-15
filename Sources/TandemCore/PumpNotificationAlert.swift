import Foundation

/// Urgency classification for a pump notification, used to pick the delivery treatment when
/// forwarding notifications to an external alert system (e.g. LoopKit's `Alert`
/// interruption level). Deliberately LoopKit-free so the mapping is testable on platforms
/// without the binary framework.
public enum PumpNotificationSeverity {
    /// Informational only; may be delivered quietly.
    case informational
    /// The user should see this promptly (breaks through focus modes where permitted).
    case timeSensitive
    /// Insulin delivery is (or may be) stopped; must break through mute/Do Not Disturb
    /// where the hosting app holds the critical-alerts entitlement.
    case critical
}

public extension NotificationItem.NotificationType {
    /// How urgently a notification of this category must reach the user. Alarms and
    /// malfunctions accompany stopped or compromised insulin delivery; alerts and CGM alerts
    /// are actionable but not immediately dangerous; reminders are informational.
    var severity: PumpNotificationSeverity {
        switch self {
        case .alarm, .malfunction:
            return .critical
        case .alert, .cgmAlert:
            return .timeSensitive
        case .reminder:
            return .informational
        }
    }
}

// MARK: - Alert identifier slugs
//
// Human-readable middle segment of `NotificationItem.stableIdentifier`
// (`<category>.<slug>.<id>`). Hosts (e.g. Trio's alert catalog) key severity and display
// grouping on `<category>.<slug>` without hardcoding Tandem bit positions; the trailing id
// keeps per-bit identity and acknowledgement routing.
//
// These strings are ALERT IDENTITY and must stay stable: they are persisted in
// `issuedAlertIdentifiers`, recorded in LoopKit's alert store, and matched by host
// catalogs. They are deliberately explicit literals — never derived from enum case names —
// so renaming a case cannot silently change alert identity. Variants of the same
// user-facing condition (alternate bit positions across firmware) share one slug; unknown
// `DEFAULT_*` bits fall through to "other".

public extension AlertStatusResponse.AlertResponseType {
    var alertSlug: String {
        switch self {
        case .LOW_INSULIN_ALERT, .LOW_INSULIN_ALERT2: return "lowInsulin"
        case .USB_CONNECTION_ALERT: return "usbConnection"
        case .LOW_POWER_ALERT, .LOW_POWER_ALERT2: return "lowPower"
        case .DATA_ERROR_ALERT: return "dataError"
        case .AUTO_OFF_ALERT: return "autoOff"
        case .MAX_BASAL_RATE_ALERT: return "maxBasalRate"
        case .POWER_SOURCE_ALERT: return "powerSource"
        case .MIN_BASAL_ALERT, .MIN_BASAL_ALERT2: return "minBasal"
        case .CONNECTION_ERROR_ALERT, .CONNECTION_ERROR_ALERT2: return "connectionError"
        case .INCOMPLETE_BOLUS_ALERT: return "incompleteBolus"
        case .INCOMPLETE_TEMP_RATE_ALERT: return "incompleteTempRate"
        case .INCOMPLETE_CARTRIDGE_CHANGE_ALERT: return "incompleteCartridgeChange"
        case .INCOMPLETE_FILL_TUBING_ALERT: return "incompleteFillTubing"
        case .INCOMPLETE_FILL_CANNULA_ALERT: return "incompleteFillCannula"
        case .INCOMPLETE_SETTING_ALERT: return "incompleteSetting"
        case .MAX_BASAL_ALERT: return "maxBasal"
        case .LOW_TRANSMITTER_ALERT: return "lowTransmitter"
        case .TRANSMITTER_ALERT: return "transmitter"
        case .SENSOR_EXPIRING_ALERT: return "sensorExpiring"
        case .PUMP_REBOOTING_ALERT: return "pumpRebooting"
        case .DEVICE_CONNECTION_ERROR: return "deviceConnectionError"
        case .CGM_GRAPH_REMOVED: return "cgmGraphRemoved"
        case .INCOMPLETE_CALIBRATION: return "incompleteCalibration"
        case .CALIBRATION_TIMEOUT: return "calibrationTimeout"
        case .INVALID_TRANSMITTER_ID: return "invalidTransmitterId"
        case .BUTTON_ALERT: return "button"
        case .QUICK_BOLUS_ALERT: return "quickBolus"
        case .BASAL_IQ_ALERT: return "basalIQ"
        case .TRANSMITTER_END_OF_LIFE: return "transmitterEndOfLife"
        case .CGM_ERROR, .CGM_ERROR2, .CGM_ERROR3: return "cgmError"
        case .TRANSMITTER_EXPIRING_ALERT, .TRANSMITTER_EXPIRING_ALERT2, .TRANSMITTER_EXPIRING_ALERT3:
            return "transmitterExpiring"
        case .CGM_UNAVAILABLE: return "cgmUnavailable"
        case .FILL_TUBING_STILL_IN_PROGRESS: return "fillTubingInProgress"
        case .DEVICE_PAIRED: return "devicePaired"
        default: return "other"
        }
    }
}

public extension AlarmStatusResponse.AlarmResponseType {
    var alertSlug: String {
        switch self {
        case .CARTRIDGE_ALARM_DELIVERY_NOT_STOPPED, .CARTRIDGE_ALARM_SPOOL_MOVE, .CARTRIDGE_ALARM_P2,
             .CARTRIDGE_ALARM_VENT_NOT_WORKING, .CARTRIDGE_ALARM_LIQ_EX, .CARTRIDGE_ALARM_DELIVERY_REQUEST_FAIL,
             .CARTRIDGE_ALARM_MOTOR_PICASSO, .CARTRIDGE_ALARM_MOTOR_CART_RANGE_LOW, .CARTRIDGE_ALARM_MOTOR_STALL,
             .CARTRIDGE_ALARM_MOTOR_VENT_STALL, .CARTRIDGE_ALARM_MOTOR_HALL_EFFECT_FAIL:
            return "cartridge"
        case .OCCLUSION_ALARM, .OCCLUSION_ALARM2: return "occlusion"
        case .PUMP_RESET_ALARM: return "pumpReset"
        case .AUTO_OFF_ALARM: return "autoOff"
        case .EMPTY_CARTRIDGE_ALARM: return "emptyCartridge"
        case .TEMPERATURE_ALARM, .TEMPERATURE_ALARM2, .TEMPERATURE_ALARM3: return "temperature"
        case .BATTERY_SHUTDOWN_ALARM: return "batteryShutdown"
        case .INVALID_DATE_ALARM: return "invalidDate"
        case .RESUME_PUMP_ALARM, .RESUME_PUMP_ALARM2: return "resumePump"
        case .ALTITUDE_ALARM: return "altitude"
        case .STUCK_BUTTON_ALARM: return "stuckButton"
        case .ATMOSPHERIC_PRESSURE_OUT_OF_RANGE_ALARM: return "atmosphericPressure"
        case .CARTRIDGE_REMOVED_ALARM: return "cartridgeRemoved"
        default: return "other"
        }
    }
}

public extension CGMAlertStatusResponse.CGMAlert {
    var alertSlug: String {
        switch self {
        case .FIXED_LOW_CGM_ALERT: return "fixedLow"
        case .HIGH_CGM_ALERT: return "high"
        case .LOW_CGM_ALERT: return "low"
        case .CALIBRATION_REQUEST_CGM_ALERT: return "calibrationRequest"
        case .RISE_CGM_ALERT: return "rise"
        case .RAPID_RISE_CGM_ALERT: return "rapidRise"
        case .FALL_CGM_ALERT: return "fall"
        case .RAPID_FALL_CGM_ALERT: return "rapidFall"
        case .LOW_CALIBRATION_ERROR_CGM_ALERT: return "lowCalibrationError"
        case .HIGH_CALIBRATION_ERROR_CGM_ALERT: return "highCalibrationError"
        case .SENSOR_FAILED_CGM_ALERT: return "sensorFailed"
        case .SENSOR_EXPIRING_CGM_ALERT, .SENSOR_EXPIRING_CGM_ALERT2: return "sensorExpiring"
        case .SENSOR_EXPIRED_CGM_ALERT: return "sensorExpired"
        case .OUT_OF_RANGE_CGM_ALERT: return "outOfRange"
        case .FIRST_START_CALIBRATION_CGM_ALERT: return "firstStartCalibration"
        case .SECOND_START_CALIBRATION_CGM_ALERT: return "secondStartCalibration"
        case .CALIBRATION_REQUIRED_CGM_ALERT: return "calibrationRequired"
        case .LOW_TRANSMITTER_CGM_ALERT: return "lowTransmitter"
        case .TRANSMITTER_CGM_ALERT: return "transmitter"
        case .SENSOR_REUSE: return "sensorReuse"
        case .TEMPERATURE_CGM_ALERT: return "temperature"
        case .FAILED_CONNECTION_CGM_ALERT: return "failedConnection"
        case .TRANSMITTER_EXPIRED_CGM_ALERT: return "transmitterExpired"
        case .PUMP_BLUETOOTH_ERROR_CGM_ALERT: return "pumpBluetoothError"
        default: return "other"
        }
    }
}

// MARK: - Short titles
//
// Two-to-three word titles for externally-surfaced notifications (lock screen, AlarmKit),
// where a long title wraps or is truncated. The full pump description stays in the body.
// Cases with no title fall back to the generic category title (e.g. "Pump Alarm").

public extension AlarmStatusResponse.AlarmResponseType {
    /// Short title for this alarm, or nil when the bit has no known meaning.
    var shortTitle: String? {
        switch self {
        case .CARTRIDGE_ALARM_DELIVERY_NOT_STOPPED, .CARTRIDGE_ALARM_SPOOL_MOVE, .CARTRIDGE_ALARM_P2, .CARTRIDGE_ALARM_VENT_NOT_WORKING, .CARTRIDGE_ALARM_LIQ_EX, .CARTRIDGE_ALARM_DELIVERY_REQUEST_FAIL, .CARTRIDGE_ALARM_MOTOR_PICASSO, .CARTRIDGE_ALARM_MOTOR_CART_RANGE_LOW, .CARTRIDGE_ALARM_MOTOR_STALL, .CARTRIDGE_ALARM_MOTOR_VENT_STALL, .CARTRIDGE_ALARM_MOTOR_HALL_EFFECT_FAIL:
            return String(localized: "Cartridge Error", comment: "Short notification title for the Tandem cartridge alarm")
        case .OCCLUSION_ALARM, .OCCLUSION_ALARM2:
            return String(localized: "Occlusion Detected", comment: "Short notification title for the Tandem occlusion alarm")
        case .PUMP_RESET_ALARM:
            return String(localized: "Pump Reset", comment: "Short notification title for the Tandem pump reset alarm")
        case .AUTO_OFF_ALARM:
            return String(localized: "Pump Auto-Off", comment: "Short notification title for the Tandem auto-off alarm")
        case .EMPTY_CARTRIDGE_ALARM:
            return String(localized: "Cartridge Empty", comment: "Short notification title for the Tandem empty cartridge alarm")
        case .TEMPERATURE_ALARM, .TEMPERATURE_ALARM2, .TEMPERATURE_ALARM3:
            return String(localized: "Unsafe Temperature", comment: "Short notification title for the Tandem temperature alarm")
        case .BATTERY_SHUTDOWN_ALARM:
            return String(localized: "Battery Shutdown", comment: "Short notification title for the Tandem battery shutdown alarm")
        case .INVALID_DATE_ALARM:
            return String(localized: "Invalid Pump Date", comment: "Short notification title for the Tandem invalid date alarm")
        case .RESUME_PUMP_ALARM, .RESUME_PUMP_ALARM2:
            return String(localized: "Resume Pump", comment: "Short notification title for the Tandem resume pump alarm")
        case .ALTITUDE_ALARM:
            return String(localized: "Unsafe Altitude", comment: "Short notification title for the Tandem altitude alarm")
        case .STUCK_BUTTON_ALARM:
            return String(localized: "Stuck Button", comment: "Short notification title for the Tandem stuck button alarm")
        case .ATMOSPHERIC_PRESSURE_OUT_OF_RANGE_ALARM:
            return String(localized: "Unsafe Air Pressure", comment: "Short notification title for the Tandem atmospheric pressure alarm")
        case .CARTRIDGE_REMOVED_ALARM:
            return String(localized: "Cartridge Removed", comment: "Short notification title for the Tandem cartridge removed alarm")
        default: return nil
        }
    }
}

public extension AlertStatusResponse.AlertResponseType {
    /// Short title for this alert, or nil when the bit has no known meaning.
    var shortTitle: String? {
        switch self {
        case .LOW_INSULIN_ALERT, .LOW_INSULIN_ALERT2:
            return String(localized: "Low Insulin", comment: "Short notification title for the Tandem low insulin alert")
        case .USB_CONNECTION_ALERT:
            return String(localized: "USB Not Charging", comment: "Short notification title for the Tandem USB connection alert")
        case .LOW_POWER_ALERT, .LOW_POWER_ALERT2:
            return String(localized: "Low Pump Battery", comment: "Short notification title for the Tandem low power alert")
        case .AUTO_OFF_ALERT:
            return String(localized: "Auto-Off Warning", comment: "Short notification title for the Tandem auto-off alert")
        case .MAX_BASAL_RATE_ALERT:
            return String(localized: "Max Basal Rate", comment: "Short notification title for the Tandem max basal rate alert")
        case .POWER_SOURCE_ALERT:
            return String(localized: "Charging Problem", comment: "Short notification title for the Tandem power source alert")
        case .MIN_BASAL_ALERT, .MIN_BASAL_ALERT2:
            return String(localized: "Minimum Basal Rate", comment: "Short notification title for the Tandem min basal alert")
        case .INCOMPLETE_BOLUS_ALERT:
            return String(localized: "Incomplete Bolus", comment: "Short notification title for the Tandem incomplete bolus alert")
        case .INCOMPLETE_TEMP_RATE_ALERT:
            return String(localized: "Incomplete Temp Rate", comment: "Short notification title for the Tandem incomplete temp rate alert")
        case .INCOMPLETE_CARTRIDGE_CHANGE_ALERT:
            return String(localized: "Incomplete Cartridge Change", comment: "Short notification title for the Tandem incomplete cartridge change alert")
        case .INCOMPLETE_FILL_TUBING_ALERT:
            return String(localized: "Incomplete Fill Tubing", comment: "Short notification title for the Tandem incomplete fill tubing alert")
        case .INCOMPLETE_FILL_CANNULA_ALERT:
            return String(localized: "Incomplete Fill Cannula", comment: "Short notification title for the Tandem incomplete fill cannula alert")
        case .MAX_BASAL_ALERT:
            return String(localized: "Max Basal Reached", comment: "Short notification title for the Tandem max basal alert")
        case .LOW_TRANSMITTER_ALERT:
            return String(localized: "Low Transmitter Battery", comment: "Short notification title for the Tandem low transmitter alert")
        case .TRANSMITTER_ALERT:
            return String(localized: "Transmitter Alert", comment: "Short notification title for the Tandem transmitter alert")
        case .SENSOR_EXPIRING_ALERT:
            return String(localized: "Sensor Expiring", comment: "Short notification title for the Tandem sensor expiring alert")
        case .PUMP_REBOOTING_ALERT:
            return String(localized: "Pump Rebooting", comment: "Short notification title for the Tandem pump rebooting alert")
        case .CGM_GRAPH_REMOVED:
            return String(localized: "CGM Graph Removed", comment: "Short notification title for the Tandem CGM graph removed alert")
        case .INCOMPLETE_CALIBRATION:
            return String(localized: "Incomplete Calibration", comment: "Short notification title for the Tandem incomplete calibration alert")
        case .CALIBRATION_TIMEOUT:
            return String(localized: "Calibration Timeout", comment: "Short notification title for the Tandem calibration timeout alert")
        case .INVALID_TRANSMITTER_ID:
            return String(localized: "Invalid Transmitter ID", comment: "Short notification title for the Tandem invalid transmitter ID alert")
        case .BUTTON_ALERT:
            return String(localized: "Button Disabled", comment: "Short notification title for the Tandem button alert")
        case .QUICK_BOLUS_ALERT:
            return String(localized: "Incomplete Quick Bolus", comment: "Short notification title for the Tandem quick bolus alert")
        case .BASAL_IQ_ALERT:
            return String(localized: "Basal-IQ Reduced Basal", comment: "Short notification title for the Tandem Basal-IQ alert")
        case .TRANSMITTER_END_OF_LIFE:
            return String(localized: "Transmitter End-of-Life", comment: "Short notification title for the Tandem transmitter end of life alert")
        case .CGM_ERROR, .CGM_ERROR2, .CGM_ERROR3:
            return String(localized: "CGM Error", comment: "Short notification title for the Tandem CGM error alert")
        case .TRANSMITTER_EXPIRING_ALERT, .TRANSMITTER_EXPIRING_ALERT2, .TRANSMITTER_EXPIRING_ALERT3:
            return String(localized: "Transmitter Expiring", comment: "Short notification title for the Tandem transmitter expiring alert")
        case .CGM_UNAVAILABLE:
            return String(localized: "CGM Unavailable", comment: "Short notification title for the Tandem CGM unavailable alert")
        case .FILL_TUBING_STILL_IN_PROGRESS:
            return String(localized: "Fill Tubing Unfinished", comment: "Short notification title for the Tandem fill tubing in progress alert")
        case .CONTROL_IQ_LOW:
            return String(localized: "Control-IQ Reduced Basal", comment: "Short notification title for the Tandem Control-IQ low alert")
        case .DEVICE_PAIRED:
            return String(localized: "Device Paired", comment: "Short notification title for the Tandem device paired alert")
        default: return nil
        }
    }
}

public extension CGMAlertStatusResponse.CGMAlert {
    /// Short title for this CGM alert, or nil when the bit has no known meaning.
    var shortTitle: String? {
        switch self {
        case .FIXED_LOW_CGM_ALERT:
            return String(localized: "Urgent Low Glucose", comment: "Short notification title for the Tandem fixed low CGM alert")
        case .HIGH_CGM_ALERT:
            return String(localized: "High Glucose", comment: "Short notification title for the Tandem high CGM alert")
        case .LOW_CGM_ALERT:
            return String(localized: "Low Glucose", comment: "Short notification title for the Tandem low CGM alert")
        case .CALIBRATION_REQUEST_CGM_ALERT:
            return String(localized: "Calibration Request", comment: "Short notification title for the Tandem calibration request CGM alert")
        case .RISE_CGM_ALERT:
            return String(localized: "Glucose Rising", comment: "Short notification title for the Tandem rise CGM alert")
        case .RAPID_RISE_CGM_ALERT:
            return String(localized: "Glucose Rising Fast", comment: "Short notification title for the Tandem rapid rise CGM alert")
        case .FALL_CGM_ALERT:
            return String(localized: "Glucose Falling", comment: "Short notification title for the Tandem fall CGM alert")
        case .RAPID_FALL_CGM_ALERT:
            return String(localized: "Glucose Falling Fast", comment: "Short notification title for the Tandem rapid fall CGM alert")
        case .LOW_CALIBRATION_ERROR_CGM_ALERT, .HIGH_CALIBRATION_ERROR_CGM_ALERT:
            return String(localized: "Calibration Error", comment: "Short notification title for the Tandem calibration error CGM alert")
        case .SENSOR_FAILED_CGM_ALERT:
            return String(localized: "Sensor Failed", comment: "Short notification title for the Tandem sensor failed CGM alert")
        case .SENSOR_EXPIRING_CGM_ALERT, .SENSOR_EXPIRING_CGM_ALERT2:
            return String(localized: "Sensor Expiring", comment: "Short notification title for the Tandem sensor expiring CGM alert")
        case .SENSOR_EXPIRED_CGM_ALERT:
            return String(localized: "Sensor Expired", comment: "Short notification title for the Tandem sensor expired CGM alert")
        case .OUT_OF_RANGE_CGM_ALERT:
            return String(localized: "CGM Signal Loss", comment: "Short notification title for the Tandem out of range CGM alert")
        case .FIRST_START_CALIBRATION_CGM_ALERT, .SECOND_START_CALIBRATION_CGM_ALERT:
            return String(localized: "Startup Calibration", comment: "Short notification title for the Tandem startup calibration CGM alert")
        case .CALIBRATION_REQUIRED_CGM_ALERT:
            return String(localized: "Calibration Required", comment: "Short notification title for the Tandem calibration required CGM alert")
        case .LOW_TRANSMITTER_CGM_ALERT:
            return String(localized: "Low Transmitter Battery", comment: "Short notification title for the Tandem low transmitter CGM alert")
        case .TRANSMITTER_CGM_ALERT:
            return String(localized: "Transmitter Error", comment: "Short notification title for the Tandem transmitter CGM alert")
        case .URGENT_LOW_SOON_CGM_ALERT:
            return String(localized: "Urgent Low Soon", comment: "Short notification title for the Tandem urgent low soon CGM alert")
        case .SENSOR_REUSE:
            return String(localized: "Sensor Reuse", comment: "Short notification title for the Tandem sensor reuse CGM alert")
        case .TEMPERATURE_CGM_ALERT:
            return String(localized: "CGM Temperature", comment: "Short notification title for the Tandem temperature CGM alert")
        case .FAILED_CONNECTION_CGM_ALERT:
            return String(localized: "CGM Connection Failed", comment: "Short notification title for the Tandem failed connection CGM alert")
        case .CHECK_SENSOR_CGM_ALERT:
            return String(localized: "Check Sensor", comment: "Short notification title for the Tandem check sensor CGM alert")
        case .EGV_UNUSABLE_CGM_ALERT:
            return String(localized: "Glucose Unavailable", comment: "Short notification title for the Tandem unusable reading CGM alert")
        case .GRACE_PERIOD_START_CGM_ALERT:
            return String(localized: "Grace Period Started", comment: "Short notification title for the Tandem grace period start CGM alert")
        case .GRACE_PERIOD_EXPIRING_SOON_CGM_ALERT:
            return String(localized: "Grace Period Ending", comment: "Short notification title for the Tandem grace period expiring CGM alert")
        case .TRANSMITTER_EXPIRED_CGM_ALERT:
            return String(localized: "Transmitter Expired", comment: "Short notification title for the Tandem transmitter expired CGM alert")
        case .PUMP_BLUETOOTH_ERROR_CGM_ALERT:
            return String(localized: "Pump Bluetooth Error", comment: "Short notification title for the Tandem pump Bluetooth error CGM alert")
        case .TRANSMITTER_EXPIRING_CGM_ALERT, .TRANSMITTER_EXPIRING_CGM_ALERT2:
            return String(localized: "Transmitter Expiring", comment: "Short notification title for the Tandem transmitter expiring CGM alert")
        case .UNAVAILABLE_CGM_ALERT:
            return String(localized: "CGM Unavailable", comment: "Short notification title for the Tandem CGM unavailable alert")
        default: return nil
        }
    }
}

public extension NotificationItem {
    var severity: PumpNotificationSeverity {
        type.severity
    }

    /// Human-readable condition slug for this notification, resolved from the category's
    /// enum by bit position. Unknown bits (and reminders, which are never surfaced as
    /// LoopKit alerts) report "other". Malfunctions have no slug — their identifier is
    /// `malfunction.<aamId>`.
    var alertSlug: String {
        switch type {
        case .alert:
            return AlertStatusResponse.AlertResponseType(rawValue: Int(notificationId))?.alertSlug ?? "other"
        case .alarm:
            return AlarmStatusResponse.AlarmResponseType(rawValue: Int(notificationId))?.alertSlug ?? "other"
        case .cgmAlert:
            return CGMAlertStatusResponse.CGMAlert(rawValue: Int(notificationId))?.alertSlug ?? "other"
        case .reminder, .malfunction:
            return "other"
        }
    }

    /// Short title for an externally-surfaced notification, e.g. "Occlusion Detected".
    /// Unknown bits, reminders and malfunctions use the category title, e.g. "Pump Alarm".
    var alertTitle: String {
        if let shortTitle {
            return shortTitle
        }
        switch type {
        case .cgmAlert:
            return type.title
        default:
            return "Pump \(type.title)"
        }
    }

    /// Condition-specific short title, resolved from the category's enum by bit position.
    var shortTitle: String? {
        switch type {
        case .alert:
            return AlertStatusResponse.AlertResponseType(rawValue: Int(notificationId))?.shortTitle
        case .alarm:
            return AlarmStatusResponse.AlarmResponseType(rawValue: Int(notificationId))?.shortTitle
        case .cgmAlert:
            return CGMAlertStatusResponse.CGMAlert(rawValue: Int(notificationId))?.shortTitle
        case .reminder, .malfunction:
            return nil
        }
    }

    /// Body for an externally-surfaced notification. Prefers the pump-provided description;
    /// for malfunctions the `name` is the `HighestAamResponse.errorString` fault code
    /// (e.g. "12-0x2071"), which is appended so support can identify the fault.
    var alertBody: String {
        if type == .malfunction, displayTitle != name {
            return "\(displayTitle) (\(name))"
        }
        return displayTitle
    }

    /// Label for the acknowledge action. Dismissible notifications are cleared on the pump
    /// when acknowledged; malfunctions cannot be dismissed remotely, so acknowledging only
    /// silences the phone-side notification.
    var acknowledgeActionLabel: String {
        canDismiss ? "Dismiss" : "OK"
    }
}
