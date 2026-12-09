enum FoodGroup {
  natural(1, '자연식품'),
  delivery(2, '배달 음식'),
  packaged(4, '완제품');

  const FoodGroup(this.mask, this.label);
  final int mask;
  final String label;
}

enum ConvenienceStore {
  cu(1, 'CU'),
  gs25(2, 'GS25'),
  sevenEleven(4, '세븐일레븐'),
  emart24(8, '이마트24');

  const ConvenienceStore(this.mask, this.label);
  final int mask;
  final String label;
}

class FoodSearchFilter {
  const FoodSearchFilter({this.group, this.store})
      : assert(store == null || group == FoodGroup.packaged);

  final FoodGroup? group;
  final ConvenienceStore? store;

  bool get isUnfiltered => group == null && store == null;
}
