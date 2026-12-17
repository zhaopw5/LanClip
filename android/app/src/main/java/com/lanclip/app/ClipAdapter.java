package com.lanclip.app;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Bitmap;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ImageView;
import android.widget.ProgressBar;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.core.content.ContextCompat;
import androidx.recyclerview.widget.RecyclerView;

import com.google.android.material.button.MaterialButton;
import com.google.android.material.card.MaterialCardView;

import java.util.ArrayList;
import java.util.List;

/**
 * History list: one card per text or image clip. Newest clips are at index 0.
 * Image thumbnails are loaded with authentication through MediaStore.
 */
public class ClipAdapter extends RecyclerView.Adapter<ClipAdapter.BaseHolder> {

    public interface Listener {
        void onCopyRequested(Clip clip);
    }

    private static final int TYPE_TEXT = 0;
    private static final int TYPE_IMAGE = 1;

    private final List<Clip> items = new ArrayList<>();
    private final Context context;
    private final I18n i18n;
    private final Prefs prefs;
    private final MediaStore mediaStore;
    private final Listener listener;

    public ClipAdapter(Context context, Listener listener) {
        this.context = context.getApplicationContext();
        this.i18n = I18n.get(this.context);
        this.prefs = Prefs.get(this.context);
        this.mediaStore = MediaStore.get(this.context);
        this.listener = listener;
    }

    public void setItems(List<Clip> newItems) {
        items.clear();
        if (newItems != null) {
            items.addAll(newItems);
        }
        notifyDataSetChanged();
    }

    /** Id of the clip at a position, used to restore the scroll anchor after a re-sort. */
    public String getClipIdAt(int position) {
        return position >= 0 && position < items.size() ? items.get(position).id : null;
    }

    @Override
    public int getItemCount() {
        return items.size();
    }

    @Override
    public int getItemViewType(int position) {
        return items.get(position).isImage() ? TYPE_IMAGE : TYPE_TEXT;
    }

    @NonNull
    @Override
    public BaseHolder onCreateViewHolder(@NonNull ViewGroup parent, int viewType) {
        LayoutInflater inflater = LayoutInflater.from(parent.getContext());
        if (viewType == TYPE_IMAGE) {
            return new ImageHolder(inflater.inflate(R.layout.item_clip_image, parent, false));
        }
        return new TextHolder(inflater.inflate(R.layout.item_clip_text, parent, false));
    }

    @Override
    public void onBindViewHolder(@NonNull BaseHolder holder, int position) {
        holder.bind(items.get(position));
    }

    @Override
    public void onViewRecycled(@NonNull BaseHolder holder) {
        holder.recycle();
        super.onViewRecycled(holder);
    }

    // ------------------------------------------------------------------ helpers

    private String sourceLabel(Clip clip) {
        if (clip.isFromPc()) {
            return i18n.t("android.main.source_pc");
        }
        if (clip.isFromPhone()) {
            String name = clip.sourceName == null ? "" : clip.sourceName.trim();
            if (name.isEmpty() || name.equalsIgnoreCase(prefs.getDeviceName())) {
                return i18n.t("android.main.source_self");
            }
            return i18n.t("android.main.source_other", "name", name);
        }
        String name = clip.sourceName == null || clip.sourceName.trim().isEmpty()
                ? i18n.t("common.unknown") : clip.sourceName.trim();
        return i18n.t("android.main.source_other", "name", name);
    }

    private int[] sourceColors(Clip clip) {
        if (clip.isFromPc()) {
            return new int[]{
                    ContextCompat.getColor(context, R.color.brand_blue_soft),
                    ContextCompat.getColor(context, R.color.brand_blue)};
        }
        if (clip.isFromPhone()) {
            return new int[]{
                    ContextCompat.getColor(context, R.color.brand_teal_soft),
                    ContextCompat.getColor(context, R.color.brand_teal_dark)};
        }
        return new int[]{
                ContextCompat.getColor(context, R.color.surface_variant),
                ContextCompat.getColor(context, R.color.text_secondary)};
    }

    // ------------------------------------------------------------------ holders

    abstract static class BaseHolder extends RecyclerView.ViewHolder {
        final TextView tvSource;
        final TextView tvKind;
        final TextView tvTime;
        final MaterialButton btnCopy;

        BaseHolder(@NonNull View itemView) {
            super(itemView);
            tvSource = itemView.findViewById(R.id.tvSource);
            tvKind = itemView.findViewById(R.id.tvKind);
            tvTime = itemView.findViewById(R.id.tvTime);
            btnCopy = itemView.findViewById(R.id.btnCopy);
        }

        void bindCommon(Clip clip, String sourceText, int[] colors, String kindText, String timeText,
                        String copyText, String copyDescription) {
            tvSource.setText(sourceText);
            tvSource.setBackgroundTintList(ColorStateList.valueOf(colors[0]));
            tvSource.setTextColor(colors[1]);
            tvKind.setText(kindText);
            tvTime.setText(timeText);
            btnCopy.setText(copyText);
            btnCopy.setContentDescription(copyDescription);
        }

        abstract void bind(Clip clip);

        void recycle() {
        }
    }

    final class TextHolder extends BaseHolder {
        final TextView tvText;

        TextHolder(@NonNull View itemView) {
            super(itemView);
            tvText = itemView.findViewById(R.id.tvText);
        }

        @Override
        void bind(final Clip clip) {
            String source = sourceLabel(clip);
            bindCommon(clip, source, sourceColors(clip), i18n.t("common.text"),
                    TimeText.format(context, clip.createdAt),
                    i18n.t("common.copy"), i18n.t("android.cd.copy"));
            tvText.setText(clip.text);
            View.OnClickListener copy = v -> listener.onCopyRequested(clip);
            itemView.setOnClickListener(copy);
            btnCopy.setOnClickListener(copy);
        }
    }

    final class ImageHolder extends BaseHolder {
        private static final int STATE_LOADING = 0;
        private static final int STATE_LOADED = 1;
        private static final int STATE_FAILED = 2;

        final MaterialCardView imageBox;
        final ImageView ivImage;
        final ProgressBar progressImage;
        final View imageError;
        final TextView tvImageError;
        final TextView tvImageMeta;

        private Clip currentClip;
        private String currentId;
        private String metaText = "";
        private int imageState = STATE_LOADING;

        ImageHolder(@NonNull View itemView) {
            super(itemView);
            imageBox = itemView.findViewById(R.id.imageBox);
            ivImage = itemView.findViewById(R.id.ivImage);
            progressImage = itemView.findViewById(R.id.progressImage);
            imageError = itemView.findViewById(R.id.imageError);
            tvImageError = itemView.findViewById(R.id.tvImageError);
            tvImageMeta = itemView.findViewById(R.id.tvImageMeta);
        }

        @Override
        void bind(final Clip clip) {
            currentClip = clip;
            currentId = clip.id;
            imageState = STATE_LOADING;
            String source = sourceLabel(clip);
            bindCommon(clip, source, sourceColors(clip), i18n.t("common.image"),
                    TimeText.format(context, clip.createdAt),
                    i18n.t("common.copy"), i18n.t("android.cd.copy"));
            metaText = i18n.t("android.main.image_meta", "width", String.valueOf(clip.width),
                    "height", String.valueOf(clip.height));
            tvImageMeta.setText(metaText);
            tvImageError.setText(i18n.t("android.main.image_failed"));
            progressImage.setVisibility(View.VISIBLE);
            imageError.setVisibility(View.GONE);
            ivImage.setVisibility(View.INVISIBLE);
            ivImage.setImageDrawable(null);
            ivImage.setContentDescription(i18n.t("android.main.image_loading"));
            View.OnClickListener copy = v -> listener.onCopyRequested(clip);
            itemView.setOnClickListener(copy);
            btnCopy.setOnClickListener(copy);
            imageBox.setOnClickListener(v -> {
                if (imageState == STATE_FAILED) {
                    retry();
                } else {
                    listener.onCopyRequested(clip);
                }
            });
            load();
        }

        private void load() {
            final String id = currentId;
            if (id == null) {
                return;
            }
            mediaStore.loadBitmap(id, 1200, 800, new MediaStore.BitmapCallback() {
                @Override
                public void onBitmap(Bitmap bitmap) {
                    if (!id.equals(currentId)) {
                        return;
                    }
                    imageState = STATE_LOADED;
                    progressImage.setVisibility(View.GONE);
                    imageError.setVisibility(View.GONE);
                    ivImage.setImageBitmap(bitmap);
                    ivImage.setVisibility(View.VISIBLE);
                    ivImage.setContentDescription(metaText);
                }

                @Override
                public void onError(ApiException error) {
                    if (!id.equals(currentId)) {
                        return;
                    }
                    imageState = STATE_FAILED;
                    progressImage.setVisibility(View.GONE);
                    ivImage.setVisibility(View.INVISIBLE);
                    imageError.setVisibility(View.VISIBLE);
                    tvImageError.setText(i18n.t("android.main.image_failed"));
                    ivImage.setContentDescription(i18n.t("android.main.image_failed"));
                    LogStore.appWarn("thumbnail load failed: id=" + id + " " + error.describeForLog());
                }
            });
        }

        private void retry() {
            if (currentClip == null) {
                return;
            }
            imageState = STATE_LOADING;
            progressImage.setVisibility(View.VISIBLE);
            imageError.setVisibility(View.GONE);
            ivImage.setContentDescription(i18n.t("android.main.image_loading"));
            load();
        }

        @Override
        void recycle() {
            currentId = null;
            currentClip = null;
            ivImage.setImageDrawable(null);
        }
    }
}
