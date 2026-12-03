enum UserRole {
  customer,
  staff,
  organizer,
  admin,
  unknown;

  static UserRole fromWire(String value) => switch (value) {
        'CUSTOMER' => customer,
        'STAFF' => staff,
        'ORGANIZER' => organizer,
        'ADMIN' => admin,
        _ => unknown,
      };
}
