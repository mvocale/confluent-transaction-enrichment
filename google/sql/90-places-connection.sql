-- Short-lived OAuth access token: fine for a test, not for production (see README, "Authentication").
CREATE CONNECTION rest_places WITH ('type'='rest','endpoint'='https://places.googleapis.com','token'='${GOOGLE_ACCESS_TOKEN}');
