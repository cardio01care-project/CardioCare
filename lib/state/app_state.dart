import 'package:flutter/foundation.dart';
import '../data/api.dart';
import '../data/models.dart';

class AppState extends ChangeNotifier {
  AppState(this.api);
  final CardioApi api;
  UserProfile? user;
  DoctorLink link = const DoctorLink(LinkStatus.none);

  Future<void> signIn(String email, String pass, Role role) async {
    user = await api.signIn(email, pass, role);
    if (user!.role == Role.patient) link = await api.myLink();
    notifyListeners();
  }

  Future<void> register({required String email, required String password, required Role role, required String name,
      int? age, String? sex, List<String> conditions = const [], String? specialty}) async {
    user = await api.register(email: email, password: password, role: role, name: name, age: age, sex: sex,
        conditions: conditions, specialty: specialty);
    link = role == Role.patient ? await api.myLink() : const DoctorLink(LinkStatus.none);
    notifyListeners();
  }

  Future<void> refreshLink() async {
    link = await api.myLink();
    notifyListeners();
  }

  Future<void> signOut() async {
    await api.signOut();
    user = null;
    notifyListeners();
  }
}
