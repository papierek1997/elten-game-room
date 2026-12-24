require_relative "base"
require_relative "board_game"
require_relative "card_game"
require_relative "four_in_a_row"
require_relative "tic_tac_toe"
require_relative "chess"
require_relative "cribbage_support/cribbage_table"
require_relative "belote_support/belote_table"
require_relative "jass_support/jass_table"
require_relative "hearts_support/hearts_table"
require_relative "french_tarot_support/french_tarot_table"
require_relative "backgammon"
require_relative "checkers"
require_relative "reversi"
require_relative "ludo"
require_relative "ludo_two_gates"
require_relative "spades"
require_relative "bridge"
require_relative "bouillabaisse"
require_relative "scopa"
require_relative "farkle"
require_relative "cat_head_tail"
require_relative "ninety_nine"
require_relative "mille_bornes"
require_relative "tysiac"
require_relative "three_five_eight"
require_relative "categories"
require_relative "monopoly"
require_relative "yahtzee"
require_relative "uno"
require_relative "poker"
require_relative "makao"
require_relative "quiz_party"
require_relative "cash_auction"
require_relative "rummy"
require_relative "domino"
require_relative "mexican_train"
require_relative "scrabble"
require_relative "taboo"
require_relative "biblios"
require_relative "battleship"
require_relative "mancala"
require_relative "krowa"
require_relative "mania_pisania"
require_relative "axel_pong"
require_relative "audio_ball"
require_relative "power_empires"
require_relative "deathmatch"
require_relative "darts"
require_relative "war"
require_relative "scientific_war"
require_relative "duck_racing"
require_relative "mahjong"
require_relative "blackjack"
require_relative "blackjack_dice"
require_relative "bingo"
require_relative "dice_poker"
require_relative "kosciane"
require_relative "balut"
require_relative "liars_dice"
require_relative "go"
require_relative "roulette"
require_relative "billiards"
require_relative "registry"

module GameRoomGames
  CATALOG = GameRoomGames::Registry.new([
    GameRoomGames::FourInARow,
    GameRoomGames::TicTacToe,
    GameRoomGames::Chess,
    GameRoomGames::CribbageTable,
    GameRoomGames::BeloteTable,
    GameRoomGames::JassTable,
    GameRoomGames::HeartsTable,
    GameRoomGames::FrenchTarotTable,
    GameRoomGames::Backgammon,
    GameRoomGames::Checkers,
    GameRoomGames::Reversi,
    GameRoomGames::Ludo,
    GameRoomGames::LudoTwoGates,
    GameRoomGames::Spades,
    GameRoomGames::Bridge,
    GameRoomGames::Bouillabaisse,
    GameRoomGames::Scopa,
    GameRoomGames::Farkle,
    GameRoomGames::CatHeadTail,
    GameRoomGames::NinetyNine,
    GameRoomGames::MilleBornes,
    GameRoomGames::Tysiac,
    GameRoomGames::ThreeFiveEight,
    GameRoomGames::Categories,
    GameRoomGames::Monopoly,
    GameRoomGames::Yahtzee,
    GameRoomGames::Uno,
    GameRoomGames::Poker,
    GameRoomGames::Makao,
    GameRoomGames::QuizParty,
    GameRoomGames::CashAuction,
    GameRoomGames::Rummy,
    GameRoomGames::Domino,
    GameRoomGames::MexicanTrain,
    GameRoomGames::Scrabble,
    GameRoomGames::Taboo,
    GameRoomGames::Biblios,
    GameRoomGames::Battleship,
    GameRoomGames::Mancala,
    GameRoomGames::Krowa,
    GameRoomGames::ManiaPisania,
    GameRoomGames::AxelPong,
    GameRoomGames::AudioBall,
    GameRoomGames::PowerEmpires,
    GameRoomGames::Deathmatch,
    GameRoomGames::Darts,
    GameRoomGames::War,
    GameRoomGames::ScientificWar,
    GameRoomGames::DuckRacing,
    GameRoomGames::Mahjong,
    GameRoomGames::Blackjack,
    GameRoomGames::BlackjackDice,
    GameRoomGames::Bingo,
    GameRoomGames::DicePoker,
    GameRoomGames::Kosciane,
    GameRoomGames::Balut,
    GameRoomGames::LiarsDice,
    GameRoomGames::Go,
    GameRoomGames::Roulette,
    GameRoomGames::Billiards
  ])
end
