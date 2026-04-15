class ENV {
  ENV._();

  static const String HOST = "app.3ecandy.com";
  static const String PATH = "desktop_api";

  static const String API_BASE_URL   = "https://$HOST/$PATH";
  static const String LOGIN_URL      = "$API_BASE_URL/login.php";
  static const String DASHBOARD_URL  = "$API_BASE_URL/dashboard.php";
  static const String USERS_URL      = "$API_BASE_URL/users.php";
  static const String PRODUCTS_URL   = "$API_BASE_URL/products.php";
  static const String INVENTORY_URL  = "$API_BASE_URL/inventory.php";
  static const String DELIVERIES_URL = "$API_BASE_URL/deliveries.php";
  static const String REPORTS_URL    = "$API_BASE_URL/reports.php";
}