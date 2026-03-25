/// Environment configuration — mirrors your Java ENV class.
class ENV {
  ENV._();

  static const String DB_HOST     = "192.168.0.71";
  static const String DB_PORT     = "3306";
  static const String DB_NAME     = "threeetoys";
  static const String DB_USER     = "newton";
  static const String DB_PASSWORD = "nssi";

  static const String API_BASE_URL   = "http://$DB_HOST/threeetoys_api";
  static const String LOGIN_URL      = "$API_BASE_URL/login.php";
  static const String DASHBOARD_URL  = "$API_BASE_URL/dashboard.php";
  static const String USERS_URL      = "$API_BASE_URL/users.php";
  static const String PRODUCTS_URL   = "$API_BASE_URL/products.php";
  static const String INVENTORY_URL   = "$API_BASE_URL/inventory.php";
  static const String DELIVERIES_URL  = "$API_BASE_URL/deliveries.php";
  static const String REPORTS_URL = "$API_BASE_URL/reports.php";


}