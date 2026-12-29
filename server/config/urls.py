from django.contrib import admin
from django.urls import path
from rest_framework_simplejwt.views import TokenObtainPairView, TokenRefreshView

from syncapi import views

urlpatterns = [
    path("admin/", admin.site.urls),
    path("api/register/", views.RegisterView.as_view()),
    path("api/token/", TokenObtainPairView.as_view()),
    path("api/token/refresh/", TokenRefreshView.as_view()),
    path("api/me/", views.MeView.as_view()),
    path("api/health/", views.HealthView.as_view()),
    path("api/sync/<slug:entity>/", views.SyncView.as_view()),
]
