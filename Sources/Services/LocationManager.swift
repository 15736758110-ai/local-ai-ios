import Foundation
import CoreLocation
import Combine

// 本机定位管理器：获取所在城市 / 区域，仅用于本地热点新闻与天气；结果不上传账号后台。
// 用户拒绝授权后按通用热点处理；定位精度受系统授权模式影响。
final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var cityName: String = ""
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
    }

    func requestLocation() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let geocoder = CLGeocoder()
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            guard let self = self else { return }
            guard let placemark = placemarks?.first else { return }
            DispatchQueue.main.async {
                self.cityName = placemark.locality ?? placemark.subAdministrativeArea ?? ""
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 定位失败时保持空城市名，界面回退到通用热点；不弹窗上报错误。
        DispatchQueue.main.async {
            self.cityName = ""
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        if authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        }
    }

    // 是否允许使用定位：授权已批准才返回 true；其余状态回退到通用热点。
    var locationAllowed: Bool {
        switch authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            return true
        default:
            return false
        }
    }

    // 城市名称字符数；供定位状态展示与上下文占用估算。
    var cityNameCharacterCount: Int {
        return cityName.count
    }
}
