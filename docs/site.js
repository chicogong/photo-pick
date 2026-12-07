for (const gallery of document.querySelectorAll("[data-gallery]")) {
  const image = gallery.querySelector("[data-screen]");
  const caption = gallery.querySelector("[data-caption]");
  for (const button of gallery.querySelectorAll("button[data-image]")) {
    button.addEventListener("click", () => {
      for (const item of gallery.querySelectorAll("button[data-image]")) {
        item.setAttribute("aria-pressed", String(item === button));
      }
      image.src = button.dataset.image;
      image.alt = button.dataset.alt;
      caption.textContent = button.dataset.description;
    });
  }
}
