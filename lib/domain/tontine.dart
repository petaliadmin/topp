/// Achat groupé de traceurs : chacun cotise, chacun est équipé à son tour.
class Tontine {
  const Tontine({
    required this.members,
    required this.dailyContribution,
    required this.trackerPrice,
  }) : assert(members > 0 && dailyContribution > 0 && trackerPrice > 0);

  final int members;

  /// Montants en francs CFA, toujours entiers.
  final int dailyContribution;
  final int trackerPrice;

  int get daysPerTurn => (trackerPrice / (members * dailyContribution)).ceil();
  int get totalDays => daysPerTurn * members;
  int get totalPerMember => totalDays * dailyContribution;
  int dayOfTurn(int turn) => turn * daysPerTurn;
}
