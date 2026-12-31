class Artist < ApplicationRecord
  belongs_to :anime, optional: true
  has_many :songs, dependent: :restrict_with_error
  has_many :review_tasks, as: :target, dependent: :destroy
  has_many :from_relations, class_name: "ArtistRelation", foreign_key: :from_artist_id, dependent: :destroy, inverse_of: :from_artist
  has_many :to_relations, class_name: "ArtistRelation", foreign_key: :to_artist_id, dependent: :destroy, inverse_of: :to_artist
  has_many :credit_member_relations, -> { credited_in }, class_name: "ArtistRelation", foreign_key: :to_artist_id, inverse_of: :to_artist
  has_many :credit_members, through: :credit_member_relations, source: :from_artist
  has_many :joint_credit_relations, -> { credited_in }, class_name: "ArtistRelation", foreign_key: :from_artist_id, inverse_of: :from_artist
  has_many :joint_credits, through: :joint_credit_relations, source: :to_artist
  # voice_of: 声優（person）→ キャラクター、member_of: メンバー（person / character）→ ユニット
  has_many :voiced_character_relations, -> { voice_of }, class_name: "ArtistRelation", foreign_key: :from_artist_id, inverse_of: :from_artist
  has_many :voiced_characters, through: :voiced_character_relations, source: :to_artist
  has_many :voice_actor_relations, -> { voice_of }, class_name: "ArtistRelation", foreign_key: :to_artist_id, inverse_of: :to_artist
  has_many :voice_actors, through: :voice_actor_relations, source: :from_artist
  has_many :unit_relations, -> { member_of }, class_name: "ArtistRelation", foreign_key: :from_artist_id, inverse_of: :from_artist
  has_many :units, through: :unit_relations, source: :to_artist
  has_many :unit_member_relations, -> { member_of }, class_name: "ArtistRelation", foreign_key: :to_artist_id, inverse_of: :to_artist
  has_many :unit_members, through: :unit_member_relations, source: :from_artist

  # joint: 連名のクレジット。メンバーとは credited_in で結ぶ
  enum :artist_type, { person: 0, unit: 1, character: 2, joint: 3 }

  belongs_to :created_by_user, class_name: "User", optional: true
  belongs_to :updated_by_user, class_name: "User", optional: true

  before_validation :format_names

  validates :name, presence: true
  validates :artist_type, presence: true
  validates :anime_id, presence: true, if: :character?
  validates :spotify_artist_id, uniqueness: { allow_nil: true }
  # Spotify に連名のアーティストは存在しない。メンバーの ID を付けると、ユニーク制約のため
  # メンバー本人のレコードがその ID を取れなくなる
  validates :spotify_artist_id, absence: { message: :joint_artist }, if: :joint?

  # 見直しタスクで種別と関係をまだ調べていない
  scope :unclassified, -> { where(classified_at: nil) }
  scope :search, ->(q) { where("name ILIKE :q OR name_kana ILIKE :q", q: "%#{sanitize_sql_like(q)}%") }
  # 声優は種別を増やさず、voice_of の関係を持つ person で表す
  scope :voice_actors_only, -> { person.where(id: ArtistRelation.voice_of.select(:from_artist_id)) }
  # ユニット（「MYTH & ROID」など、名前に区切りを含むが連名ではないもの）は、種別をユニットにすれば外れる
  scope :order_by_songs_count, -> { order(Arel.sql("(SELECT COUNT(*) FROM songs WHERE songs.artist_id = artists.id) DESC"), name: :asc) }
  scope :unsplit_joint_candidates, -> { where.not(artist_type: [ :joint, :unit ]).where("name ~* ?", JointNameSplitter::SQL_PATTERN) }

  # 取り込みジョブの部分失敗で残った、曲に紐づかないアーティストを抽出する。
  # 手動で登録したものを巻き込まないよう、AIボットが作成したものだけを対象にする。
  scope :orphans, -> {
    where(created_by_user: User.ai_bot)
      .where.missing(:songs)
      .where.missing(:from_relations)
      .where.missing(:to_relations)
  }

  def edited_by_human?
    updated_by_user.present? && !updated_by_user.ai?
  end

  # 取り込みは誰でも個人で作るので、その後に誰も種別を確かめていなければ、個人であることに根拠は無い。
  # 声優・メンバーの関係があれば、個人として扱われた根拠があるとみなす
  def untouched_import?
    person? && classified_at.nil? && !edited_by_human? &&
      from_relations.where.not(relation_type: :credited_in).none? && to_relations.where.not(relation_type: :credited_in).none?
  end

  private

    # 表示値は NameFormatter で整え、照合用のキーは normalized_* に持たせる。
    # 表示は書かれた表記を尊重し、重複判定は表記揺れを無視する、という要件を両立させるため
    # （SQLではNFKC正規化ができないので、キーをカラムとして持つ必要がある）。
    def format_names
      self.name = NameFormatter.call(name)
      self.name_kana = NameFormatter.call(name_kana)
      self.normalized_name = NameNormalizer.call(name)
      self.normalized_name_kana = name_kana.presence && NameNormalizer.call(name_kana)
    end
end
