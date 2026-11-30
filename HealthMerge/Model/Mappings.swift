import Foundation
import HealthKit

/// export.xml 中的字符串常量 -> HealthKit 数值/枚举的映射表。
/// 全部用 HealthKit 的 Swift 枚举取 rawValue，避免手抄数字出错（拼错会直接编译失败）。
enum Mappings {

    static let workoutTypeIdentifier = HKObjectType.workoutType().identifier

    // MARK: 分类值（HKCategorySample.value）

    static let categoryValues: [String: Int] = {
        var m: [String: Int] = [:]
        m["HKCategoryValueNotApplicable"] = HKCategoryValue.notApplicable.rawValue

        m["HKCategoryValueSleepAnalysisInBed"] = HKCategoryValueSleepAnalysis.inBed.rawValue
        m["HKCategoryValueSleepAnalysisAsleep"] = HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
        m["HKCategoryValueSleepAnalysisAsleepUnspecified"] = HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
        m["HKCategoryValueSleepAnalysisAwake"] = HKCategoryValueSleepAnalysis.awake.rawValue
        m["HKCategoryValueSleepAnalysisAsleepCore"] = HKCategoryValueSleepAnalysis.asleepCore.rawValue
        m["HKCategoryValueSleepAnalysisAsleepDeep"] = HKCategoryValueSleepAnalysis.asleepDeep.rawValue
        m["HKCategoryValueSleepAnalysisAsleepREM"] = HKCategoryValueSleepAnalysis.asleepREM.rawValue

        m["HKCategoryValueAppleStandHourStood"] = HKCategoryValueAppleStandHour.stood.rawValue
        m["HKCategoryValueAppleStandHourIdle"] = HKCategoryValueAppleStandHour.idle.rawValue

        m["HKCategoryValueMenstrualFlowUnspecified"] = HKCategoryValueMenstrualFlow.unspecified.rawValue
        m["HKCategoryValueMenstrualFlowLight"] = HKCategoryValueMenstrualFlow.light.rawValue
        m["HKCategoryValueMenstrualFlowMedium"] = HKCategoryValueMenstrualFlow.medium.rawValue
        m["HKCategoryValueMenstrualFlowHeavy"] = HKCategoryValueMenstrualFlow.heavy.rawValue
        m["HKCategoryValueMenstrualFlowNone"] = HKCategoryValueMenstrualFlow.none.rawValue

        m["HKCategoryValueOvulationTestResultNegative"] = HKCategoryValueOvulationTestResult.negative.rawValue
        m["HKCategoryValueOvulationTestResultPositive"] = HKCategoryValueOvulationTestResult.luteinizingHormoneSurge.rawValue
        m["HKCategoryValueOvulationTestResultLuteinizingHormoneSurge"] = HKCategoryValueOvulationTestResult.luteinizingHormoneSurge.rawValue
        m["HKCategoryValueOvulationTestResultIndeterminate"] = HKCategoryValueOvulationTestResult.indeterminate.rawValue
        m["HKCategoryValueOvulationTestResultEstrogenSurge"] = HKCategoryValueOvulationTestResult.estrogenSurge.rawValue

        m["HKCategoryValueCervicalMucusQualityDry"] = HKCategoryValueCervicalMucusQuality.dry.rawValue
        m["HKCategoryValueCervicalMucusQualitySticky"] = HKCategoryValueCervicalMucusQuality.sticky.rawValue
        m["HKCategoryValueCervicalMucusQualityCreamy"] = HKCategoryValueCervicalMucusQuality.creamy.rawValue
        m["HKCategoryValueCervicalMucusQualityWatery"] = HKCategoryValueCervicalMucusQuality.watery.rawValue
        m["HKCategoryValueCervicalMucusQualityEggWhite"] = HKCategoryValueCervicalMucusQuality.eggWhite.rawValue

        m["HKCategoryValueSeverityUnspecified"] = HKCategoryValueSeverity.unspecified.rawValue
        m["HKCategoryValueSeverityNotPresent"] = HKCategoryValueSeverity.notPresent.rawValue
        m["HKCategoryValueSeverityMild"] = HKCategoryValueSeverity.mild.rawValue
        m["HKCategoryValueSeverityModerate"] = HKCategoryValueSeverity.moderate.rawValue
        m["HKCategoryValueSeveritySevere"] = HKCategoryValueSeverity.severe.rawValue

        m["HKCategoryValuePresencePresent"] = HKCategoryValuePresence.present.rawValue
        m["HKCategoryValuePresenceNotPresent"] = HKCategoryValuePresence.notPresent.rawValue

        m["HKCategoryValueAppetiteChangesUnspecified"] = HKCategoryValueAppetiteChanges.unspecified.rawValue
        m["HKCategoryValueAppetiteChangesNoChange"] = HKCategoryValueAppetiteChanges.noChange.rawValue
        m["HKCategoryValueAppetiteChangesDecreased"] = HKCategoryValueAppetiteChanges.decreased.rawValue
        m["HKCategoryValueAppetiteChangesIncreased"] = HKCategoryValueAppetiteChanges.increased.rawValue

        m["HKCategoryValueContraceptiveUnspecified"] = HKCategoryValueContraceptive.unspecified.rawValue
        m["HKCategoryValueContraceptiveImplant"] = HKCategoryValueContraceptive.implant.rawValue
        m["HKCategoryValueContraceptiveInjection"] = HKCategoryValueContraceptive.injection.rawValue
        m["HKCategoryValueContraceptiveIntrauterineDevice"] = HKCategoryValueContraceptive.intrauterineDevice.rawValue
        m["HKCategoryValueContraceptiveIntravaginalRing"] = HKCategoryValueContraceptive.intravaginalRing.rawValue
        m["HKCategoryValueContraceptiveOral"] = HKCategoryValueContraceptive.oral.rawValue
        m["HKCategoryValueContraceptivePatch"] = HKCategoryValueContraceptive.patch.rawValue

        m["HKCategoryValuePregnancyTestResultNegative"] = HKCategoryValuePregnancyTestResult.negative.rawValue
        m["HKCategoryValuePregnancyTestResultPositive"] = HKCategoryValuePregnancyTestResult.positive.rawValue
        m["HKCategoryValuePregnancyTestResultIndeterminate"] = HKCategoryValuePregnancyTestResult.indeterminate.rawValue

        m["HKCategoryValueProgesteroneTestResultNegative"] = HKCategoryValueProgesteroneTestResult.negative.rawValue
        m["HKCategoryValueProgesteroneTestResultPositive"] = HKCategoryValueProgesteroneTestResult.positive.rawValue
        m["HKCategoryValueProgesteroneTestResultIndeterminate"] = HKCategoryValueProgesteroneTestResult.indeterminate.rawValue

        m["HKCategoryValueEnvironmentalAudioExposureEventMomentaryLimit"] = HKCategoryValueEnvironmentalAudioExposureEvent.momentaryLimit.rawValue
        m["HKCategoryValueHeadphoneAudioExposureEventSevenDayLimit"] = HKCategoryValueHeadphoneAudioExposureEvent.sevenDayLimit.rawValue
        m["HKCategoryValueLowCardioFitnessEventLowFitness"] = HKCategoryValueLowCardioFitnessEvent.lowFitness.rawValue

        m["HKCategoryValueAppleWalkingSteadinessEventInitialLow"] = HKCategoryValueAppleWalkingSteadinessEvent.initialLow.rawValue
        m["HKCategoryValueAppleWalkingSteadinessEventInitialVeryLow"] = HKCategoryValueAppleWalkingSteadinessEvent.initialVeryLow.rawValue
        m["HKCategoryValueAppleWalkingSteadinessEventRepeatLow"] = HKCategoryValueAppleWalkingSteadinessEvent.repeatLow.rawValue
        m["HKCategoryValueAppleWalkingSteadinessEventRepeatVeryLow"] = HKCategoryValueAppleWalkingSteadinessEvent.repeatVeryLow.rawValue
        return m
    }()

    /// 返回 nil 表示无法识别（该条记录会被跳过并记入日志）。
    static func categoryValue(_ raw: String?) -> Int? {
        guard let raw = raw, !raw.isEmpty else { return HKCategoryValue.notApplicable.rawValue }
        if let n = Int(raw) { return n }
        return categoryValues[raw]
    }

    // MARK: 体能训练类型

    static let workoutActivityTypes: [String: HKWorkoutActivityType] = {
        let pairs: [(String, HKWorkoutActivityType)] = [
            ("AmericanFootball", .americanFootball), ("Archery", .archery), ("AustralianFootball", .australianFootball),
            ("Badminton", .badminton), ("Baseball", .baseball), ("Basketball", .basketball), ("Bowling", .bowling),
            ("Boxing", .boxing), ("Climbing", .climbing), ("Cricket", .cricket), ("CrossTraining", .crossTraining),
            ("Curling", .curling), ("Cycling", .cycling), ("Elliptical", .elliptical), ("EquestrianSports", .equestrianSports),
            ("Fencing", .fencing), ("Fishing", .fishing), ("FunctionalStrengthTraining", .functionalStrengthTraining),
            ("Golf", .golf), ("Gymnastics", .gymnastics), ("Handball", .handball), ("Hiking", .hiking), ("Hockey", .hockey),
            ("Hunting", .hunting), ("Lacrosse", .lacrosse), ("MartialArts", .martialArts), ("MindAndBody", .mindAndBody),
            ("PaddleSports", .paddleSports), ("Play", .play), ("PreparationAndRecovery", .preparationAndRecovery),
            ("Racquetball", .racquetball), ("Rowing", .rowing), ("Rugby", .rugby), ("Running", .running),
            ("Sailing", .sailing), ("SkatingSports", .skatingSports), ("SnowSports", .snowSports), ("Soccer", .soccer),
            ("Softball", .softball), ("Squash", .squash), ("StairClimbing", .stairClimbing), ("SurfingSports", .surfingSports),
            ("Swimming", .swimming), ("TableTennis", .tableTennis), ("Tennis", .tennis), ("TrackAndField", .trackAndField),
            ("TraditionalStrengthTraining", .traditionalStrengthTraining), ("Volleyball", .volleyball), ("Walking", .walking),
            ("WaterFitness", .waterFitness), ("WaterPolo", .waterPolo), ("WaterSports", .waterSports), ("Wrestling", .wrestling),
            ("Yoga", .yoga), ("Barre", .barre), ("CoreTraining", .coreTraining), ("CrossCountrySkiing", .crossCountrySkiing),
            ("DownhillSkiing", .downhillSkiing), ("Flexibility", .flexibility),
            ("HighIntensityIntervalTraining", .highIntensityIntervalTraining), ("JumpRope", .jumpRope),
            ("Kickboxing", .kickboxing), ("Pilates", .pilates), ("Snowboarding", .snowboarding), ("Stairs", .stairs),
            ("StepTraining", .stepTraining), ("WheelchairWalkPace", .wheelchairWalkPace),
            ("WheelchairRunPace", .wheelchairRunPace), ("TaiChi", .taiChi), ("MixedCardio", .mixedCardio),
            ("HandCycling", .handCycling), ("DiscSports", .discSports), ("FitnessGaming", .fitnessGaming),
            ("CardioDance", .cardioDance), ("SocialDance", .socialDance), ("Pickleball", .pickleball),
            ("Cooldown", .cooldown), ("SwimBikeRun", .swimBikeRun), ("Transition", .transition),
            ("UnderwaterDiving", .underwaterDiving), ("Other", .other),
            // 已废弃的旧类型，映射到当前对应的类型
            ("Dance", .cardioDance), ("DanceInspiredTraining", .cardioDance), ("MixedMetabolicCardioTraining", .mixedCardio),
        ]
        var m: [String: HKWorkoutActivityType] = [:]
        for (k, v) in pairs { m["HKWorkoutActivityType" + k] = v }
        return m
    }()

    static func workoutActivityType(_ raw: String?) -> HKWorkoutActivityType {
        guard let raw = raw else { return .other }
        if let t = workoutActivityTypes[raw] { return t }
        if let n = UInt(raw), let t = HKWorkoutActivityType(rawValue: n) { return t }
        return .other
    }

    static let workoutEventTypes: [String: HKWorkoutEventType] = [
        "HKWorkoutEventTypePause": .pause,
        "HKWorkoutEventTypeResume": .resume,
        "HKWorkoutEventTypeLap": .lap,
        "HKWorkoutEventTypeMarker": .marker,
        "HKWorkoutEventTypeMotionPaused": .motionPaused,
        "HKWorkoutEventTypeMotionResumed": .motionResumed,
        "HKWorkoutEventTypeSegment": .segment,
        "HKWorkoutEventTypePauseOrResumeRequest": .pauseOrResumeRequest,
    ]

    // MARK: 类型分组

    /// 已知第三方 App 不能写入的类型（Apple 只读）。仅用于界面提示和预过滤；
    /// 真正的判断以运行时向 HealthKit 申请权限的结果为准（见 HealthAuth）。
    static let knownReadOnly: Set<String> = [
        "HKQuantityTypeIdentifierAppleExerciseTime",
        "HKQuantityTypeIdentifierAppleStandTime",
        "HKQuantityTypeIdentifierAppleMoveTime",
        "HKQuantityTypeIdentifierWalkingHeartRateAverage",
        "HKQuantityTypeIdentifierAtrialFibrillationBurden",
        "HKQuantityTypeIdentifierAppleWalkingSteadiness",
        "HKQuantityTypeIdentifierAppleSleepingWristTemperature",
        "HKQuantityTypeIdentifierNikeFuel",
        "HKCategoryTypeIdentifierAppleStandHour",
        "HKCategoryTypeIdentifierHighHeartRateEvent",
        "HKCategoryTypeIdentifierLowHeartRateEvent",
        "HKCategoryTypeIdentifierIrregularHeartRhythmEvent",
        "HKCategoryTypeIdentifierLowCardioFitnessEvent",
        "HKCategoryTypeIdentifierAppleWalkingSteadinessEvent",
    ]

    /// 落在体能训练时间段内、且来源相同的这些记录，会挂到对应的体能训练上（这样“健身”App 里能看到距离、能量、心率）。
    static let workoutAssociatedTypes: Set<String> = [
        "HKQuantityTypeIdentifierActiveEnergyBurned",
        "HKQuantityTypeIdentifierDistanceWalkingRunning",
        "HKQuantityTypeIdentifierDistanceCycling",
        "HKQuantityTypeIdentifierDistanceSwimming",
        "HKQuantityTypeIdentifierDistanceWheelchair",
        "HKQuantityTypeIdentifierDistanceDownhillSnowSports",
        "HKQuantityTypeIdentifierSwimmingStrokeCount",
        "HKQuantityTypeIdentifierHeartRate",
        "HKQuantityTypeIdentifierRunningPower",
        "HKQuantityTypeIdentifierRunningSpeed",
        "HKQuantityTypeIdentifierCyclingPower",
        "HKQuantityTypeIdentifierCyclingSpeed",
        "HKQuantityTypeIdentifierCyclingCadence",
    ]

    /// 旧版导出（Workout 上直接带 totalDistance）时，用活动类型推断距离属于哪种数据类型。
    static func distanceTypeIdentifier(for activity: HKWorkoutActivityType) -> String {
        switch activity {
        case .cycling, .handCycling: return "HKQuantityTypeIdentifierDistanceCycling"
        case .swimming: return "HKQuantityTypeIdentifierDistanceSwimming"
        case .wheelchairRunPace, .wheelchairWalkPace: return "HKQuantityTypeIdentifierDistanceWheelchair"
        case .downhillSkiing, .snowboarding, .snowSports: return "HKQuantityTypeIdentifierDistanceDownhillSnowSports"
        default: return "HKQuantityTypeIdentifierDistanceWalkingRunning"
        }
    }

    // MARK: 中文名称（仅用于显示）

    static let displayNames: [String: String] = [
        "HKQuantityTypeIdentifierStepCount": "步数",
        "HKQuantityTypeIdentifierDistanceWalkingRunning": "步行+跑步距离",
        "HKQuantityTypeIdentifierDistanceCycling": "骑行距离",
        "HKQuantityTypeIdentifierDistanceSwimming": "游泳距离",
        "HKQuantityTypeIdentifierFlightsClimbed": "已爬楼层",
        "HKQuantityTypeIdentifierActiveEnergyBurned": "活动能量",
        "HKQuantityTypeIdentifierBasalEnergyBurned": "静息能量",
        "HKQuantityTypeIdentifierHeartRate": "心率",
        "HKQuantityTypeIdentifierRestingHeartRate": "静息心率",
        "HKQuantityTypeIdentifierWalkingHeartRateAverage": "步行平均心率",
        "HKQuantityTypeIdentifierHeartRateVariabilitySDNN": "心率变异性",
        "HKQuantityTypeIdentifierHeartRateRecoveryOneMinute": "心率恢复",
        "HKQuantityTypeIdentifierOxygenSaturation": "血氧",
        "HKQuantityTypeIdentifierRespiratoryRate": "呼吸速率",
        "HKQuantityTypeIdentifierVO2Max": "最大摄氧量",
        "HKQuantityTypeIdentifierBodyMass": "体重",
        "HKQuantityTypeIdentifierHeight": "身高",
        "HKQuantityTypeIdentifierBodyMassIndex": "身体质量指数",
        "HKQuantityTypeIdentifierBodyFatPercentage": "体脂率",
        "HKQuantityTypeIdentifierLeanBodyMass": "去脂体重",
        "HKQuantityTypeIdentifierBloodPressureSystolic": "收缩压",
        "HKQuantityTypeIdentifierBloodPressureDiastolic": "舒张压",
        "HKQuantityTypeIdentifierBloodGlucose": "血糖",
        "HKQuantityTypeIdentifierBodyTemperature": "体温",
        "HKQuantityTypeIdentifierAppleExerciseTime": "锻炼分钟数",
        "HKQuantityTypeIdentifierAppleStandTime": "站立时间",
        "HKQuantityTypeIdentifierAppleMoveTime": "活动时间",
        "HKQuantityTypeIdentifierWalkingSpeed": "步行速度",
        "HKQuantityTypeIdentifierWalkingStepLength": "步长",
        "HKQuantityTypeIdentifierWalkingAsymmetryPercentage": "步行不对称性",
        "HKQuantityTypeIdentifierWalkingDoubleSupportPercentage": "双支撑时间",
        "HKQuantityTypeIdentifierStairAscentSpeed": "上楼速度",
        "HKQuantityTypeIdentifierStairDescentSpeed": "下楼速度",
        "HKQuantityTypeIdentifierSixMinuteWalkTestDistance": "六分钟步行距离",
        "HKQuantityTypeIdentifierAppleWalkingSteadiness": "步行稳定性",
        "HKQuantityTypeIdentifierEnvironmentalAudioExposure": "环境音量",
        "HKQuantityTypeIdentifierHeadphoneAudioExposure": "耳机音量",
        "HKQuantityTypeIdentifierAppleSleepingWristTemperature": "睡眠手腕温度",
        "HKQuantityTypeIdentifierRunningPower": "跑步功率",
        "HKQuantityTypeIdentifierRunningSpeed": "跑步速度",
        "HKQuantityTypeIdentifierRunningStrideLength": "跑步步长",
        "HKQuantityTypeIdentifierRunningVerticalOscillation": "垂直振幅",
        "HKQuantityTypeIdentifierRunningGroundContactTime": "触地时间",
        "HKQuantityTypeIdentifierPhysicalEffort": "体能消耗",
        "HKQuantityTypeIdentifierTimeInDaylight": "日光下时间",
        "HKQuantityTypeIdentifierDietaryWater": "饮水",
        "HKQuantityTypeIdentifierDietaryEnergyConsumed": "膳食能量",
        "HKQuantityTypeIdentifierDietaryCaffeine": "咖啡因",
        "HKCategoryTypeIdentifierSleepAnalysis": "睡眠",
        "HKCategoryTypeIdentifierMindfulSession": "正念",
        "HKCategoryTypeIdentifierAppleStandHour": "站立小时",
        "HKCategoryTypeIdentifierHighHeartRateEvent": "高心率通知",
        "HKCategoryTypeIdentifierLowHeartRateEvent": "低心率通知",
        "HKCategoryTypeIdentifierIrregularHeartRhythmEvent": "心律不齐通知",
        "HKCategoryTypeIdentifierAudioExposureEvent": "噪音通知",
        "HKCategoryTypeIdentifierEnvironmentalAudioExposureEvent": "环境噪音通知",
        "HKCategoryTypeIdentifierHeadphoneAudioExposureEvent": "耳机音量通知",
        "HKCategoryTypeIdentifierHandwashingEvent": "洗手",
        "HKCategoryTypeIdentifierToothbrushingEvent": "刷牙",
        "HKCategoryTypeIdentifierMenstrualFlow": "月经",
        "HKCategoryTypeIdentifierLowCardioFitnessEvent": "心肺适能过低通知",
        "HKCategoryTypeIdentifierAppleWalkingSteadinessEvent": "步行稳定性通知",
        "HKCorrelationTypeIdentifierBloodPressure": "血压（成对记录）",
        "HKCorrelationTypeIdentifierFood": "食物（组合记录）",
        "HKWorkoutTypeIdentifier": "体能训练",
    ]

    static func displayName(_ identifier: String) -> String {
        if let n = displayNames[identifier] { return n }
        for prefix in ["HKQuantityTypeIdentifier", "HKCategoryTypeIdentifier", "HKCorrelationTypeIdentifier", "HKDataTypeIdentifier"] {
            if identifier.hasPrefix(prefix) { return String(identifier.dropFirst(prefix.count)) }
        }
        return identifier
    }

    static let otherElementNames: [String: String] = [
        "ActivitySummary": "活动圆环每日汇总（Apple 不允许第三方写入）",
        "Me": "个人资料：生日/性别/血型（Apple 不允许第三方写入）",
        "ClinicalRecord": "健康记录（临床，只读）",
        "Audiogram": "听力图（本工具未实现）",
        "VisionPrescription": "视力处方（本工具未实现）",
    ]
}
