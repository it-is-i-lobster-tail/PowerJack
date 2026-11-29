// Where "Get PowerJack" goes: the public TestFlight beta for now, the App Store link once it's live.
window.POWERJACK_STORE_URL = "https://testflight.apple.com/join/2tvrfEYy";
document.addEventListener("DOMContentLoaded", () => {
  const url = window.POWERJACK_STORE_URL;
  const beta = url.includes("testflight.apple.com");
  document.querySelectorAll("[data-store]").forEach((link) => {
    if (!url) {
      link.removeAttribute("href");
      link.setAttribute("aria-disabled", "true");
      link.querySelector("span").textContent = "Coming soon to the App Store";
      return;
    }
    link.href = url;
    if (beta) link.querySelector("span").textContent = link.dataset.beta || "Join the beta on TestFlight";
  });
});
