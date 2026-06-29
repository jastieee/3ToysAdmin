class ENV {
  ENV._();

  static const String HOST = "app.3ecandy.com";
  static const String PATH = "desktop_api";

  static const String API_BASE_URL   = "https://$HOST/$PATH";
  static const String LOGIN_URL      = "$API_BASE_URL/login.php";
  static const String DASHBOARD_URL  = "$API_BASE_URL/dashboard.php";
  static const String USERS_URL      = "$API_BASE_URL/users.php";
  static const String PRODUCTS_URL   = "$API_BASE_URL/products.php";
  static const String PRODUCT_UNITS_URL = "$API_BASE_URL/product_units.php";
  static const String INVENTORY_URL  = "$API_BASE_URL/inventory.php";
  static const String DELIVERIES_URL = "$API_BASE_URL/deliveries.php";
  static const String REPORTS_URL    = "$API_BASE_URL/reports.php";
  static const String REFUND_LOOKUP_URL  = "$API_BASE_URL/refund_lookup.php";
  static const String REFUND_PROCESS_URL = "$API_BASE_URL/refund_process.php";
  static const String IMPORT_STORE_INVENTORY_URL = "$API_BASE_URL/import_store_inventory.php";
  static const String STORES_WAREHOUSES_URL = "$API_BASE_URL/stores_warehouses.php";
  static const String PENDING_ITEMS_URL = "$API_BASE_URL/pending_items.php";
  static const String IMPORT_PRODUCTS_URL = "$API_BASE_URL/import_products.php";
  static const String IMPORT_WAREHOUSE_INVENTORY_URL = "$API_BASE_URL/import_warehouse_inventory.php";
  static const String SUPPLIERS_URL = "$API_BASE_URL/suppliers.php";
  static const String PROMOS_URL = "$API_BASE_URL/promos.php";
  static const String IMPORT_PRODUCT_UNITS_URL = '$API_BASE_URL/import_product_units.php';
  static const String ROLES_URL = '$API_BASE_URL/roles.php';
  static const String CHANGE_PASSWORD_URL = "$API_BASE_URL/change_password.php";

}